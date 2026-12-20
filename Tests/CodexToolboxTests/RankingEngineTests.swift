import XCTest
@testable import CodexToolboxCore

final class RankingEngineTests: XCTestCase {
    func testOfficialAverageKeepsFirstBestAndIndividualMetrics() {
        func row(_ model: String, _ effort: String, _ score: Double, _ cost: Double) -> ModelBenchmark {
            let raw = benchmark(model + effort, iq: score, cost: cost, duration: cost)
            return ModelBenchmark(id: raw.id, label: raw.label, model: model, reasoningEffort: effort,
                                  latest: raw.latest, recentDays: [])
        }
        let rows = [row("a", "persistent", 140.1, 20), row("a", "max", 140.1, 10),
                    row("a", "low", 134.7, 1), row("b", "max", 143.16, 5), row("b", "low", 126.9, 2)]
        let iq = RankingEngine.modelMeans(rows)
        XCTAssertEqual(iq.map(\.id), ["apersistent", "bmax"])
        XCTAssertEqual(iq[0].value, 138.3, accuracy: 1e-8)
        XCTAssertEqual(iq[0].formattedValue(mode: .localWeighted), "138.30")
        let source = row("c", "high", 130.615, 3)
        let edge = RankingEngine.modelMeans([ModelBenchmark(
            id: source.id, label: source.label, model: source.model, reasoningEffort: source.reasoningEffort,
            latest: source.latest, recentDays: [], officialModelMean: 130.61499999999998)])
        XCTAssertEqual(edge[0].formattedValue(mode: .localWeighted), "130.61")
        XCTAssertEqual(iq.first?.benchmark.latest?.score, 140.1)
        XCTAssertEqual(RankingEngine.rank(rows, by: .cost).first?.id, "alow")
        XCTAssertEqual(RankingEngine.rank(rows, by: .duration).count, 5)
        XCTAssertEqual(RankingEngine.rank(rows, by: .overall).count, 5)
        XCTAssertEqual(RankingEngine.rank(rows, by: .iq).first?.id, "bmax")
    }

    func testSingleMetricRankingsUseCorrectDirection() {
        let models = [
            benchmark("quality", iq: 150, cost: 30, duration: 2000),
            benchmark("balanced", iq: 120, cost: 10, duration: 1000),
            benchmark("cheap", iq: 90, cost: 2, duration: 1500)
        ]

        XCTAssertEqual(RankingEngine.rank(models, by: .iq).map(\.id), ["quality", "balanced", "cheap"])
        XCTAssertEqual(RankingEngine.rank(models, by: .cost).map(\.id), ["cheap", "balanced", "quality"])
        XCTAssertEqual(RankingEngine.rank(models, by: .duration).map(\.id), ["balanced", "cheap", "quality"])
    }

    func testCustomWeightsChangeOverallRanking() {
        let models = [
            benchmark("quality", iq: 150, cost: 30, duration: 2000),
            benchmark("balanced", iq: 120, cost: 10, duration: 1000),
            benchmark("cheap", iq: 90, cost: 2, duration: 1500)
        ]

        let qualityFirst = RankingEngine.rank(
            models,
            by: .overall,
            weights: RankingWeights(iq: 100, cost: 0, duration: 0)
        )
        let costFirst = RankingEngine.rank(
            models,
            by: .overall,
            weights: RankingWeights(iq: 0, cost: 100, duration: 0)
        )

        XCTAssertEqual(qualityFirst.first?.id, "quality")
        XCTAssertEqual(costFirst.first?.id, "cheap")
    }

    func testTiesSharePercentileButOrderingIsStable() {
        let models = [
            benchmark("zeta", iq: 120, cost: 10, duration: 1000),
            benchmark("alpha", iq: 120, cost: 10, duration: 1000),
            benchmark("lower", iq: 90, cost: 20, duration: 2000)
        ]

        let iq = RankingEngine.rank(models, by: .iq)

        XCTAssertEqual(iq.map(\.id), ["alpha", "zeta", "lower"])
        XCTAssertEqual(iq[0].percentileScore, iq[1].percentileScore)
    }

    func testMissingCoreMetricIsExcludedOnlyWhereRequired() {
        let incomplete = benchmark("incomplete", iq: 150, cost: nil, duration: 800)
        let complete = benchmark("complete", iq: 120, cost: 5, duration: 1000)

        XCTAssertEqual(RankingEngine.rank([incomplete, complete], by: .iq).count, 2)
        XCTAssertEqual(RankingEngine.rank([incomplete, complete], by: .overall).map(\.id), ["complete"])
    }

    func testSingleCandidateReceivesFullPercentile() {
        let model = benchmark("only", iq: 100, cost: 10, duration: 1000)

        XCTAssertEqual(RankingEngine.rank([model], by: .overall).first?.percentileScore, 100)
    }

    func testRadarCostEfficiencyUsesLowerSourceIndexAndDoesNotRequireIQ() {
        let expensive = benchmark(
            "expensive",
            iq: 150,
            cost: 30,
            duration: 2_000,
            combinedCostIndex: 0.0036
        )
        let efficient = benchmark(
            "efficient",
            iq: nil,
            cost: 2,
            duration: 500,
            combinedCostIndex: 0.0002
        )

        let ranked = RankingEngine.rank(
            [expensive, efficient],
            by: .overall,
            overallMode: .radarCostEfficiency
        )

        XCTAssertEqual(ranked.map(\.id), ["efficient", "expensive"])
        XCTAssertEqual(ranked.first?.value, 0.0002)
        XCTAssertEqual(ranked.first?.overallMode, .radarCostEfficiency)
        XCTAssertTrue(
            RankingEngine.rank([expensive, efficient], by: .overall).allSatisfy {
                $0.id != "efficient"
                    && $0.overallMode == .localWeighted
            }
        )
    }

    private func benchmark(
        _ id: String,
        iq: Double?,
        cost: Double?,
        duration: Double?,
        combinedCostIndex: Double? = nil
    ) -> ModelBenchmark {
        ModelBenchmark(
            id: id,
            label: id,
            model: id,
            reasoningEffort: "high",
            latest: BenchmarkRecord(
                date: "2026-07-13-pm",
                score: iq,
                status: nil,
                passed: nil,
                tasks: nil,
                wallSeconds: duration,
                costUSD: cost,
                combinedCostIndex: combinedCostIndex
            ),
            recentDays: []
        )
    }
}
