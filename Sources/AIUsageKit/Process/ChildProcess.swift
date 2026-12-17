import Foundation

/// Helpers for a `Process` that is driven directly rather than through `Command.run`.
enum ChildProcess {
    /// A task that yields the exit status. Call before `run()` so the exit can't be missed.
    /// If `run()` throws, finish the returned continuation so the task ends.
    static func exitStatus(of process: Process) -> (Task<Int32, Never>, AsyncStream<Int32>.Continuation) {
        let (stream, continuation) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { process in
            continuation.yield(process.terminationStatus)
            continuation.finish()
        }
        let task = Task {
            for await status in stream {
                return status
            }
            return -1
        }
        return (task, continuation)
    }

    /// Terminates the process after a timeout unless the returned task is cancelled first. A process that is still
    /// running `Command.killGrace` after SIGTERM gets SIGKILL, so a process that ignores SIGTERM can't hang the caller.
    static func terminate(_ process: Process, after timeout: Duration) -> Task<Void, Never> {
        Task {
            guard (try? await Task.sleep(for: timeout)) != nil, process.isRunning else {
                return
            }
            process.terminate()
            guard (try? await Task.sleep(for: Command.killGrace)) != nil else {
                return
            }
            // `isRunning` stays true until Foundation has reaped the process, so the identifier still belongs to it.
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
    }
}
