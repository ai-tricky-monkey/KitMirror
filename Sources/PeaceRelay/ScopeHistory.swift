import Foundation

struct ScopeDraft: Equatable {
    let ids: Set<String>
    var linked: Set<String>
}

struct ScopeSubmission {
    let upload, download: Set<String>
}

/// A bulk selection and all its dependent files form one undo step.
/// Each direction has a separate stack so undo never changes the other one.
struct ScopeHistory {
    var past: [ScopeDraft] = []
    var future: [ScopeDraft] = []

    mutating func remember(_ draft: ScopeDraft) {
        future.removeAll(keepingCapacity: true)
        past.append(draft)
        if past.count > 32 { past.removeFirst() }
    }

    mutating func committed(_ saved: Set<String>) {
        // Saved applications are no longer transient package dependencies,
        // even when restoring an earlier draft with undo.
        for index in past.indices { past[index].linked.subtract(saved) }
        for index in future.indices { future[index].linked.subtract(saved) }
    }
}
