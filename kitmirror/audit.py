"""Build human-readable preflight and postflight checks for a single direction."""
from . import software
from .catalog import group
from .scope import expanded, includes, manifest
from .tools import INVENTORY


def collect(engine, direction, check_login=False):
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
                    if upload:
                        account = "included"
                    elif previous.get(key):
                        account = "match" if previous[key] == mark else "mismatch"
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
    for key in sorted(requested):
        if key.startswith("package:") or key == "tools":
            continue
        paths = [p for p in source if p != INVENTORY and group(p) == key and includes(active, p)]
        matches = sum(source[p] == target.get(p) for p in paths)
        checks.append(dict(group=key, total=len(paths), matched=matches))
    if any(k == "tools" or k.startswith("package:") for k in scope):
        here = manifest(local.get(INVENTORY), engine.home)
        there = set(engine.cfg["remote_software"])
        wanted = {k for k in scope if k.startswith("package:")}
        if "tools" in scope:
            wanted = there if incoming else here
        matches = len(wanted.intersection(here if incoming else there))
        checks.append(dict(group="tools", total=len(wanted), matched=matches))
    discrepancies = [r["path"] for r in engine.rows if r["can_download" if incoming else "can_upload"]]
    file_ok = bool(checks) and all(c["total"] and c["matched"] == c["total"] for c in checks)
    version_ok = all(a["state"] == "equal" for a in applications)
    if not incoming:
        # A plugin cache name with an unknown version cannot prove version parity.
        version_ok = all(a["state"] == "equal" and a["local"] for a in applications)
    login_ok = not incoming or all(a["account"] in ("unneeded", "match") for a in applications)
    return dict(direction=direction, revision=engine.head[:10], checks=checks, applications=applications,
                discrepancies=discrepancies, complete=bool(engine.head and file_ok and not discrepancies
                                                          and version_ok and login_ok))
