import XCTest
@testable import CodexToolboxCore

final class MetricFormatterTests: XCTestCase {
    func testMetricFormatting() {
        XCTAssertEqual(MetricFormatter.detailValue(105, metric: .iq), "105")
        XCTAssertEqual(MetricFormatter.detailValue(2.429979, metric: .cost), "$2.43")
        XCTAssertEqual(MetricFormatter.detailValue(1_955, metric: .duration), "33 分钟")
        XCTAssertEqual(MetricFormatter.detailValue(82.25, metric: .overall), "82.3")
        XCTAssertEqual(MetricFormatter.menuBarValue(5_103, metric: .duration), "1.4h")
        XCTAssertEqual(MetricFormatter.compactModelName("GPT-5.6 Sol xhigh"), "5.6 Sol xh")
    }

    func testRadarCostEfficiencyKeepsSmallValuesDistinct() {
        let values = [0.0002, 0.0036, 0.0109, 0.0936, 100]
        let expected = ["0.0002", "0.0036", "0.0109", "0.0936", "100"]

        XCTAssertEqual(
            values.map {
                MetricFormatter.detailValue(
                    $0,
                    metric: .overall,
                    overallMode: .radarCostEfficiency
                )
            },
            expected
        )
        XCTAssertEqual(
            MetricFormatter.menuBarValue(
                0.0036,
                metric: .overall,
                overallMode: .radarCostEfficiency
            ),
            "0.0036"
        )
        XCTAssertEqual(
            MetricFormatter.detailValue(
                82.25,
                metric: .overall,
                overallMode: .localWeighted
            ),
            "82.3"
        )
    }

    func testBenchmarkDateFormatting() {
        func label(_ value: String, includesDetailedTime: Bool = true) -> String {
            MetricFormatter.benchmarkDateLabel(value, includesDetailedTime: includesDetailedTime,
                                               timeZone: TimeZone(secondsFromGMT: 8 * 3600)!)
        }
        XCTAssertEqual(label("2026-12-11T18:49:33.603274Z"), "2026-12-12 · 02:49:33")
        XCTAssertEqual(label("2026-07-13-pm"), "2026-07-13 · PM")
        XCTAssertEqual(label("2026-07-13-am_2"), "2026-07-13 · AM")
        XCTAssertEqual(
            label("2026-07-17T13:03:49+08:00"),
            "2026-07-17 · 13:03:49"
        )
        XCTAssertEqual(
            label("2026-07-17T07:03:49.123Z"),
            "2026-07-17 · 15:03:49"
        )
        XCTAssertEqual(
            label("2026-07-17T00:00:00Z"),
            "2026-07-17 · 08:00:00"
        )
        XCTAssertEqual(
            label("2026-07-17T12:00:00Z"),
            "2026-07-17 · 20:00:00"
        )
        XCTAssertEqual(
            label(
                "2026-07-17T13:03:49+08:00",
                includesDetailedTime: false
            ),
            "2026-07-17 · PM"
        )
        XCTAssertEqual(label("2026-07-17T24:03:49Z"), "2026-07-17")
        XCTAssertEqual(label("2026-07-13"), "2026-07-13")
        XCTAssertEqual(label("unknown"), "unknown")
    }
}
