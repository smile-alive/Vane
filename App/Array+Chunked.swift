extension Array {
    /// Consecutive slices of `size` elements; the last may be shorter.
    func chunked(into size: Int) -> [ArraySlice<Element>] {
        precondition(size > 0, "chunks need at least one element")
        return stride(from: startIndex, to: endIndex, by: size).map { self[$0..<Swift.min($0 + size, endIndex)] }
    }
}
