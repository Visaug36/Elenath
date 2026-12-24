/// Lets an actor do one thing at a time, in the order it was asked.
///
/// An actor runs one call at a time only until that call waits for something, such as the disk. Then another one can run
/// and change what the first has read. Functions that must not meet each other like that take turns:
///
/// ```swift
/// await turns.begin()
/// defer { turns.end() }
/// ```
///
/// One that throws hands its turn on too, thanks to the `defer`. One whose task is cancelled while it waits still gets
/// its turn, and hands it on like the others. A function that has the turn never calls another one that asks for it: that
/// one would wait forever.
///
/// The queue belongs to one actor, which keeps it for itself.
final class TurnQueue {
    /// Whether a call has the turn.
    private var isBusy = false
    /// Calls waiting for their turn, oldest first.
    private var waitingCalls: [CheckedContinuation<Void, Never>] = []

    /// How many calls are waiting for their turn now; for the tests.
    var waitingCount: Int { waitingCalls.count }

    /// Returns when it is this call's turn: at once if no other call has it, otherwise after every call that asked
    /// earlier has ended.
    ///
    /// It runs on the calling actor (`isolation`), so a call is in the queue before the actor turns to the next one. On
    /// its way through another executor it could be overtaken.
    func begin(isolation: isolated (any Actor)? = #isolation) async {
        guard isBusy else {
            isBusy = true
            return
        }
        await withCheckedContinuation { waitingCalls.append($0) }
    }

    /// Hands the turn to the call that has waited longest, if any. It stays taken on the way, so a call that comes
    /// before that one runs again waits behind the others.
    func end() {
        if waitingCalls.isEmpty {
            isBusy = false
        } else {
            waitingCalls.removeFirst().resume()
        }
    }
}
