import Foundation
import Observation

@Observable
@MainActor
public final class SleepTimerService {
    public private(set) var remainingSeconds: TimeInterval = 0
    public private(set) var isActive: Bool = false

    private var timerTask: Task<Void, Never>?

    public init() {}

    public func start(minutes: Int, onExpire: @escaping @MainActor () async -> Void) {
        cancel()
        let total = TimeInterval(max(1, minutes) * 60)
        remainingSeconds = total
        isActive = true

        timerTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.remainingSeconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self.remainingSeconds = max(0, self.remainingSeconds - 1)
                if self.remainingSeconds <= 0 {
                    self.isActive = false
                    await onExpire()
                    return
                }
            }
        }
    }

    public func cancel() {
        timerTask?.cancel()
        timerTask = nil
        remainingSeconds = 0
        isActive = false
    }
}
