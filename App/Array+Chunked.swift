extension Array {
    /// 将数组按每组 `size` 个元素切分为连续切片，最后一个切片可能不足 `size` 个。
    func chunked(into size: Int) -> [ArraySlice<Element>] {
        precondition(size > 0, "chunks need at least one element")
        return stride(from: startIndex, to: endIndex, by: size).map { self[$0..<Swift.min($0 + size, endIndex)] }
    }
}
