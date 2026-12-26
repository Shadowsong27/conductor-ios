public enum ToolCardRowWidths {
    public static let maxNameWidth: Double = 180
    public static let minSummaryWidth: Double = 72

    public static func widths(
        nameIdeal: Double,
        summaryIdeal: Double,
        available: Double
    ) -> (name: Double, summary: Double) {
        let name = max(0, min(nameIdeal, maxNameWidth, available - min(summaryIdeal, minSummaryWidth)))
        let summary = max(0, available - name)
        return (name: name, summary: summary)
    }
}
