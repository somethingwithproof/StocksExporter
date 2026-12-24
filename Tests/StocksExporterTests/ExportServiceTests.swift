// SPDX-FileCopyrightText: 2026 Thomas Vincent <thomasvincent@gmail.com>
// SPDX-License-Identifier: MIT

import Foundation
import XCTest
@testable import StocksExporter

final class ExportServiceTests: XCTestCase {
    private let service = ExportService.shared

    private func columns(_ ids: String...) -> [ExportColumn] {
        ExportColumn.allColumns.map {
            ExportColumn(id: $0.id, name: $0.name, isEnabled: ids.contains($0.id))
        }
    }

    func testCSVWithTheDefaultColumns() {
        XCTAssertEqual(
            service.exportToCSV(
                stocks: [.sample, StockItem(symbol: "NEW", name: "New")],
                columns: ExportColumn.allColumns, includeHeader: true),
            """
            Symbol,Company Name,Price,Change,Change %
            AAPL,Apple Inc.,185.92,2.34,1.27
            NEW,New,,,
            """)
    }

    func testCSVWithoutHeader() {
        XCTAssertEqual(
            service.exportToCSV(
                stocks: [.sample], columns: columns("symbol", "volume"), includeHeader: false),
            "AAPL,52.3M")
    }

    func testCSVQuotesSpecialCharacters() {
        let expected = [
            "A, Inc.": "\"A, Inc.\"",
            "The \"A\"": "\"The \"\"A\"\"\"",
            "A\nB": "\"A\nB\"",
            "A\rB": "\"A\rB\"",
            "A\r\nB": "\"A\r\nB\"",
        ]
        for (name, field) in expected {
            XCTAssertEqual(
                service.exportToCSV(
                    stocks: [StockItem(symbol: "A", name: name)], columns: columns("name"),
                    includeHeader: false),
                field)
        }
    }

    func testJSONKeepsTypesAndWritesMissingValuesAsNull() throws {
        let text = try service.exportToJSON(
            stocks: [.sample, StockItem(symbol: "NEW", name: "New")],
            columns: columns("symbol", "price", "volume"))
        let rows = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        XCTAssertEqual(
            rows as NSArray,
            [
                ["symbol": "AAPL", "price": 185.92, "volume": "52.3M"],
                ["symbol": "NEW", "price": NSNull(), "volume": NSNull()],
            ] as NSArray)
    }

    func testNothingToExport() throws {
        XCTAssertEqual(
            service.exportToCSV(stocks: [], columns: columns("symbol"), includeHeader: true),
            "Symbol")
        let json = try service.exportToJSON(stocks: [], columns: columns("symbol"))
        XCTAssertEqual(json.filter { !$0.isWhitespace }, "[]")
    }
}
