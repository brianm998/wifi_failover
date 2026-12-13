import SwiftUI
import Testing
@testable import WiFiFailoverUI

@Test @MainActor func statusMenuRendersOffscreenWithAppName() throws {
    let menu = StatusMenuView {}
    #expect(menu.title == "Wi-Fi Failover")

    let renderer = ImageRenderer(content: menu)
    let image = try #require(renderer.cgImage)
    #expect(image.width > 0)
    #expect(image.height > 0)
}
