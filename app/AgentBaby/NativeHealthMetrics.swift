import MetricKit

final class NativeHealthMetrics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = NativeHealthMetrics()

    func didReceive(_ payloads: [MXMetricPayload]) {
        HealthDiagnostics.begin(.app).record(.metrics, value: payloads.count)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let span = HealthDiagnostics.begin(.app)
        span.record(.crashes, value: payloads.reduce(0) { $0 + ($1.crashDiagnostics?.count ?? 0) })
        span.record(.hangs, value: payloads.reduce(0) { $0 + ($1.hangDiagnostics?.count ?? 0) })
    }
}
