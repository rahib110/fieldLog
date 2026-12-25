import Foundation

/// Exponential backoff for automatic sync retries.
struct RetryPolicy: Equatable, Sendable {
    let initialDelay: TimeInterval
    let multiplier: Double
    let maxDelay: TimeInterval

    /// 1s, 2s, 4s, 8s, then 15s between retries.
    static let `default` = RetryPolicy(initialDelay: 1, multiplier: 2, maxDelay: 15)

    /// `attempt` is 1 for the first retry after a failure.
    func delay(afterFailureCount attempt: Int) -> TimeInterval {
        let exponent = Double(max(0, attempt - 1))
        return min(initialDelay * pow(multiplier, exponent), maxDelay)
    }
}
