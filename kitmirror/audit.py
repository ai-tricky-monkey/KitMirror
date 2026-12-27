"""Build human-readable preflight and postflight checks for a single direction."""
from . import software
from .catalog import available_files, group
from .scope import expanded, includes, manifest
from .tools import INVENTORY


def collect(engine, direction, check_login=False, verifying=False):
    scope = engine.cfg[direction]
    active = expanded(scope)
    local = software.probes(engine.home, active, engine.cfg.get("offline"))
    remote = engine.doc.get("versions", {})
    previous = engine.doc.get("account_checks", {})
    consent = engine.cfg.get("check_accounts", False)
    upload = direction == "upload"
    applications, proofs = [], {}
    requested = software.selected_apps(active)
    requested.update(k for k in active if k.startswith("package:"))
    for key in sorted(requested):
        here, there = local.get(key, ""), remote.get(key, "")
        if not here and not there and (key in software.DESKTOP or
                                     (key in software.CLI and key + "-desktop" in set(local) | set(remote))):
            if key != "peaceclaude":
                continue
        account = "unneeded"
        if key in software.TITLES and (here or there):
            account = "manual"
            if check_login and consent and here:
                status, mark = software.login_info(engine.home, key, engine.cfg["owner"]["sign"])
                account = status
                if mark:
                    proofs[key] = mark
                    if upload and not verifying:
                        account = "included"
                    elif previous.get(key):
                        account = "match" if previous[key] == mark else "mismatch"
                    elif verifying:
                        account = "unrecorded"
            elif not here:
                account = "unknown"
        if not upload and not there and key in software.DESKTOP and here:
            continue
        applications.append(dict(key=key, title=software.TITLES.get(key, key.split("/", 1)[-1]),
                                 local=here, remote=there, account=account,
                                 state=software.compare_versions(here, there)))
    return applications, local, proofs


def summarize(engine, direction, applications):
    scope = engine.cfg[direction]
    active = expanded(scope)
    requested = software.groups(active)
    incoming = direction == "download"
    local, remote = engine.local, engine.doc["files"]
    source = remote if incoming else local
    target = local if incoming else remote
    # Compare normalized content including executable bits and link records.
    checks = []
    # An explicit file stays in the expected set even when it is absent at
    # both ends. A whole group only selects the portable files it actually has.
    chosen, excluded = {}, {}
    partial = {k[5:] for k in active if k.startswith("file:")}
    candidates = set(source) | partial
    if partial and not incoming:
        candidates.update(available_files(engine.home))
    for path in sorted(candidates - {INVENTORY}):
        key = group(path)
        if key not in requested:
            continue
        if includes(active, path):
            chosen.setdefault(key, []).append(path)
        else:
            excluded.setdefault(key, []).append(path)
    for key in sorted(requested):
        if key.startswith("package:") or key == "tools":
            continue
        paths = chosen.get(key, [])
        items = [dict(path=p, state="missing" if p not in source else
                      "equal" if source[p] == target.get(p) else "different") for p in paths]
        matches = sum(item["state"] == "equal" for item in items)
        items.extend(dict(path=p, state="excluded") for p in excluded.get(key, []))
        checks.append(dict(group=key, total=len(paths), matched=matches, items=items))
    if any(k == "tools" or k.startswith("package:") for k in scope):
        here = manifest(local.get(INVENTORY), engine.home)
        there = set(engine.cfg["remote_software"])
        wanted = {k for k in scope if k.startswith("package:")}
        if "tools" in scope:
            wanted = there if incoming else here
        other = here if incoming else there
        items = [dict(path=k, state="equal" if k in other else "different") for k in sorted(wanted)]
        checks.append(dict(group="tools", total=len(wanted), matched=len(wanted & other), items=items))
    discrepancies = [r["path"] for r in engine.rows if r["can_download" if incoming else "can_upload"]]
    file_ok = bool(checks) and all(c["total"] and c["matched"] == c["total"] for c in checks)
    version_ok = all(a["state"] == "equal" for a in applications)
    if not incoming:
        # A plugin cache name with an unknown version cannot prove version parity.
        version_ok = all(a["state"] == "equal" and a["local"] for a in applications)
    # An imported legacy list has names only, without per-item version checks.
    if "tools" in scope:
        version_ok = False
    login_ok = (all(a["account"] in ("unneeded", "match") for a in applications) if incoming
                else not any(a["account"] in ("unrecorded", "mismatch") for a in applications))
    if engine.cfg.get("check_accounts"):
        login_ok = login_ok and all(a["account"] == "match" for a in applications
                                    if a["key"] in ("claude", "peaceclaude"))
    return dict(direction=direction, revision=engine.head[:10], checks=checks, applications=applications,
                discrepancies=discrepancies, complete=bool(engine.head and file_ok and not discrepancies
                                                          and version_ok and login_ok))
