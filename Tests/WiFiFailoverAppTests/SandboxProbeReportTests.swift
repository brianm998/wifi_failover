import Foundation
import Testing
@testable import WiFiFailoverApp

@Test func formatsSandboxProbeWithScanCountAndNoJoin() {
    let report = SandboxProbeReport(
        isSandboxed: true,
        hasCurrentSSID: true,
        scan: .success(4),
        userKeychainStatus: 0,
        systemKeychainStatus: -25300,
        join: nil
    )

    #expect(report.formatted == """
        Sandboxed (APP_SANDBOX_CONTAINER_ID): present
        Current SSID: available
        Wi-Fi scan: 4 networks
        User Keychain OSStatus: 0
        System Keychain OSStatus: -25300
        Join: skipped
        """)
}

@Test func formatsSandboxProbeErrorsWithoutTheirDescriptions() {
    let scanError = NSError(
        domain: "TestScan",
        code: 13,
        userInfo: [NSLocalizedDescriptionKey: "private diagnostic text"]
    )
    let joinError = NSError(
        domain: "TestJoin",
        code: -25293,
        userInfo: [NSLocalizedDescriptionKey: "private diagnostic text"]
    )
    let report = SandboxProbeReport(
        isSandboxed: false,
        hasCurrentSSID: false,
        scan: .failure(.init(scanError)),
        userKeychainStatus: -25308,
        systemKeychainStatus: -25293,
        join: .failure(.init(joinError))
    )

    #expect(report.formatted == """
        Sandboxed (APP_SANDBOX_CONTAINER_ID): absent
        Current SSID: nil
        Wi-Fi scan: error TestScan (13)
        User Keychain OSStatus: -25308
        System Keychain OSStatus: -25293
        Join: error TestJoin (-25293)
        """)
}

@Test func formatsSandboxProbeWithSuccessfulJoin() {
    let report = SandboxProbeReport(
        isSandboxed: false,
        hasCurrentSSID: true,
        scan: .success(0),
        userKeychainStatus: 0,
        systemKeychainStatus: -25300,
        join: .success(())
    )

    #expect(report.formatted.hasSuffix("Join: succeeded"))
}
