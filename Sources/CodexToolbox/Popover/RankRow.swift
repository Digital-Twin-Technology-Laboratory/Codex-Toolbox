import CodexToolboxCore
import SwiftUI
import AppKit

enum RankingTableLayout {
    static let medalWidth: CGFloat = 22
    static let primaryValueWidth: CGFloat = 48
    static let rowSpacing: CGFloat = 6
    static let metricSpacing: CGFloat = 4

    static func auxiliaryMetrics(for metric: RankingMetric) -> [RankingMetric] {
        switch metric {
        case .iq:
            [.cost, .duration]
        case .cost:
            [.iq, .duration]
        case .duration:
            [.iq, .cost]
        case .overall:
            [.iq, .cost, .duration]
        }
    }

    static func widths(for metric: RankingMetric, rows: [RankedModel], scoreLabel: String,
                       overallMode: OverallRankingMode) -> [RankingMetric: CGFloat] {
        let others = auxiliaryMetrics(for: metric)
        let header = NSFont.systemFont(ofSize: 8, weight: .semibold)
        return Dictionary(uniqueKeysWithValues: ([metric] + others).map { column in
            let primary = column == metric
            let minimum: CGFloat = primary ? primaryValueWidth : (others.count == 3 ? 42 : 54)
            let title = column.displayName(scoreLabel: scoreLabel, overallMode: overallMode)
            let numberFont = NSFont.monospacedDigitSystemFont(
                ofSize: primary ? 11 : 9.5, weight: primary ? .bold : .semibold
            )
            let measured = rows.reduce((title as NSString).size(withAttributes: [.font: header]).width) { width, row in
                let value = primary ? row.value : row.benchmark.value(for: column)
                guard let value else { return width }
                let text = primary ? row.formattedValue(mode: overallMode)
                    : MetricFormatter.detailValue(value, metric: column, overallMode: overallMode)
                return max(width, (text as NSString).size(withAttributes: [.font: numberFont]).width)
            }
            return (column, min(66, max(minimum, ceil(measured) + 4)))
        })
    }
}

struct RankRow: View {
    let ranked: RankedModel
    let presentation: RankingSectionPresentation
    let showsExpandedMetrics: Bool
    let overallMode: OverallRankingMode
    let compactModelName: String
    let columnWidths: [RankingMetric: CGFloat]

    @Environment(\.dashboardTheme) private var dashboardTheme
    @Environment(\.radarScoreLabel) private var scoreLabel

    var body: some View {
        Group {
            if presentation == .compact {
                compactBody
            } else {
                regularBody
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private var regularBody: some View {
        HStack(spacing: RankingTableLayout.rowSpacing) {
            medal
                .frame(width: RankingTableLayout.medalWidth, height: RankingTableLayout.medalWidth)

            VStack(alignment: .leading, spacing: 1) {
                modelName(presentation == .expanded ? ranked.benchmark.label : compactModelName,
                          size: presentation == .expanded ? 12 : 11)
                if let statusText {
                    Text(statusText)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            if shouldShowExpandedMetrics {
                HStack(spacing: RankingTableLayout.metricSpacing) {
                    ForEach(expandedMetrics, id: \.self) { metric in
                        expandedMetricCell(metric)
                            .frame(width: columnWidths[metric], alignment: .trailing)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            valueText
                .frame(width: columnWidths[ranked.metric] ?? RankingTableLayout.primaryValueWidth, alignment: .trailing)
        }
        .frame(minHeight: presentation == .expanded ? 27 : 25)
    }

    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                medal
                    .frame(width: 18, height: 18)
                modelName(compactModelName, size: 9)
            }
            valueText
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func modelName(_ name: String, size: CGFloat) -> some View {
        let effort = presentation == .expanded ? ranked.benchmark.reasoningEffort
            : ModelCatalog.compactEffortLabel(ranked.benchmark.reasoningEffort)
        let suffix = " " + effort
        return ViewThatFits(in: .horizontal) {
            Text(name).fixedSize()
            Text(name).font(.system(size: size * 0.82, weight: .semibold)).fixedSize()
            if name.hasSuffix(suffix) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(name.dropLast(suffix.count))).lineLimit(2).minimumScaleFactor(0.82)
                    Text(effort).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(name).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: size, weight: .semibold))
        .fixedSize(horizontal: false, vertical: true)
        .help(benchmarkExplanation)
    }

    private var medal: some View {
        ZStack {
            Circle()
                .fill(medalColor.opacity(0.16))
            Text("\(ranked.position)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(medalColor)
        }
    }

    private var valueText: some View {
        Text(ranked.formattedValue(mode: effectiveOverallMode))
            .font(.system(size: presentation == .compact ? 10 : 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(dashboardTheme.palette.accent(for: ranked.metric))
            .lineLimit(1)
            .minimumScaleFactor(0.68)
    }

    private var medalColor: Color {
        switch ranked.position {
        case 1: .yellow
        case 2: .gray
        case 3: .orange
        default: .secondary
        }
    }

    private var benchmarkExplanation: String {
        let latest = ranked.benchmark.latest
        let price: String = switch latest?.priceAggregation {
        case "sum" where latest?.priceBasis == "api_equivalent_estimate": "API 等价估算费用合计"
        case "sum": "费用合计"
        case "median": "费用中位数"
        case "mean": "平均费用"
        default: "费用（聚合方式未提供）"
        }
        let duration = latest?.taskDurationLabel ?? "平均耗时"
        return ranked.benchmark.label + "\n" + price + " · USD\n\(duration) · 分钟\n通过/计分样本：\(latest?.passed.map(String.init) ?? "未提供")/\(latest?.tasks.map(String.init) ?? "未提供")\n费用样本：\(latest?.priceSamples.map(String.init) ?? "未提供") · 耗时样本：\(latest?.durationSamples.map(String.init) ?? "未提供")"
    }

    private var statusText: String? {
        guard ranked.metric != .overall,
              let latest = ranked.benchmark.latest,
              let passed = latest.passed,
              let tasks = latest.tasks else {
            return nil
        }
        return "\(passed)/\(tasks) 计分样本通过"
    }

    private var shouldShowExpandedMetrics: Bool {
        presentation == .expanded
            && showsExpandedMetrics
    }

    @ViewBuilder
    private func expandedMetricCell(_ metric: RankingMetric) -> some View {
        Group {
            if let value = ranked.benchmark.value(for: metric) {
                Text(MetricFormatter.detailValue(value, metric: metric))
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            } else {
                Text("—")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityLabel(metric.displayName(scoreLabel: scoreLabel))
        .accessibilityValue(
            ranked.benchmark.value(for: metric).map {
                MetricFormatter.detailValue($0, metric: metric)
            } ?? "暂无"
        )
    }

    private var expandedMetricSummary: String {
        expandedMetrics.compactMap { metric in
            ranked.benchmark.value(for: metric).map {
                "\(metric.displayName(scoreLabel: scoreLabel)) \(MetricFormatter.detailValue($0, metric: metric))"
            }
        }
        .joined(separator: "  ·  ")
    }

    private var expandedMetrics: [RankingMetric] {
        RankingTableLayout.auxiliaryMetrics(for: ranked.metric)
    }

    private var accessibilityDescription: String {
        let primary = "第 \(ranked.position) 名，\(ranked.benchmark.label)，\(ranked.metric.displayName(scoreLabel: scoreLabel, overallMode: effectiveOverallMode)) \(ranked.formattedValue(mode: effectiveOverallMode))"
        let status = statusText.map { "，\($0)" } ?? ""
        guard shouldShowExpandedMetrics else { return primary + status }
        return "\(primary)\(status)，其他指标：\(expandedMetricSummary)"
    }

    private var effectiveOverallMode: OverallRankingMode {
        ranked.overallMode ?? overallMode
    }
}


extension BenchmarkRecord {
    var taskDurationLabel: String? {
        guard priceAggregation == "sum", priceBasis == "api_equivalent_estimate" else { return nil }
        switch tasks {
        case 4: return "四题合计耗时"
        case 5: return "五题合计耗时"
        default: return nil
        }
    }
}
