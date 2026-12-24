// SPDX-FileCopyrightText: 2026 Thomas Vincent <thomasvincent@gmail.com>
// SPDX-License-Identifier: MIT

import Foundation
import XCTest
@testable import StocksExporter

final class CacheReaderTests: XCTestCase {
    private let caches = "Library/Caches/com.apple.stocks"
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    private func write(_ json: String, to path: String, age: TimeInterval = 0) throws {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: file)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: file.path)
    }

    private func read() async throws -> [StockItem] {
        try await CacheReader(homeDir: home).readFromCache()
    }

    private func assertNotFound(line: UInt = #line) async {
        do {
            let stocks = try await read()
            XCTFail("found \(stocks)", line: line)
        } catch CacheError.cacheNotFound {
        } catch {
            XCTFail("\(error)", line: line)
        }
    }

    func testReadsEveryField() async throws {
        try write(
            """
            {"stocks": [{"symbol": "AAPL", "name": "Apple Inc.", "price": 185.92, "change": -2,
              "changePercent": "1.27%", "marketCap": "2.89T", "volume": 52300000}]}
            """, to: "\(caches)/data.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.count, 1)
        let stock = try XCTUnwrap(stocks.first)
        XCTAssertEqual(stock.symbol, "AAPL")
        XCTAssertEqual(stock.name, "Apple Inc.")
        XCTAssertEqual(stock.price, 185.92)
        XCTAssertEqual(stock.change, -2)
        XCTAssertEqual(stock.changePercent, 1.27)
        XCTAssertEqual(stock.marketCap, "2.89T")
        XCTAssertEqual(stock.volume, "52300000")
    }

    func testAcceptsOtherKeysAndAPlainArray() async throws {
        try write(
            """
            [{"ticker": "MSFT", "shortName": "Microsoft", "regularMarketPrice": "378.91"},
             {"ticker": "TSLA"}, {"unrelated": true}]
            """, to: "\(caches)/data.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.map(\.symbol), ["MSFT", "TSLA"])
        XCTAssertEqual(stocks.map(\.name), ["Microsoft", "TSLA"])
        XCTAssertEqual(stocks.map(\.price), [378.91, nil])
    }

    func testFindsStocksInNestedLists() async throws {
        try write(
            #"{"lists": [{"title": "Mine", "items": [{"symbol": "AAPL"}, {"symbol": "MSFT"}]}]}"#,
            to: "\(caches)/data.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.map(\.symbol), ["AAPL", "MSFT"])
    }

    func testFindsStocksInsideAnEntryThatHasASymbol() async throws {
        try write(
            #"{"symbol": "AAPL", "quote": {"symbol": "AAPL"}, "related": [{"symbol": "MSFT"}]}"#,
            to: "\(caches)/data.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.map(\.symbol), ["AAPL", "MSFT"])
    }

    func testDoesNotTakeACurrencyForAStock() async throws {
        try write(
            #"{"stocks": [{"symbol": "AAPL", "currency": {"symbol": "$"}}, {"symbol": "MSFT"}]}"#,
            to: "\(caches)/data.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.map(\.symbol), ["AAPL", "MSFT"])
    }

    func testNewestUsableFileWins() async throws {
        try write(#"[{"symbol": "OLD"}]"#, to: "\(caches)/a.json", age: 200)
        try write(#"[{"symbol": "NEW"}]"#, to: "\(caches)/b.json", age: 100)
        try write("not JSON", to: "\(caches)/c.json")
        try write("{}", to: "\(caches)/d.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.map(\.symbol), ["NEW"])
    }

    func testFindsWidgetFilesDeepInChronology() async throws {
        let chronology = "Library/Group Containers/group.com.apple.Chronology"
        try write(#"[{"symbol": "NO"}]"#, to: "\(chronology)/a/b/weather.json")
        try write(#"[{"symbol": "YES"}]"#, to: "\(chronology)/a/b/Stocks-1.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.map(\.symbol), ["YES"])
    }

    func testNoCache() async throws {
        await assertNotFound()
    }

    func testAnEmptyWidgetFileIsNotAnEmptyWatchlist() async throws {
        for content in ["{}", "[]", #"{"stocks": []}"#] {
            try write(content, to: "\(caches)/watchlist.json")
            await assertNotFound()
        }
    }

    func testIgnoresNumbersThatAreNotFinite() async throws {
        try write(
            #"[{"symbol": "X", "price": "nan", "change": "inf", "changePercent": "nan%"}]"#,
            to: "\(caches)/data.json")
        let stocks = try await read()
        XCTAssertEqual(stocks.map(\.price), [nil])
        XCTAssertEqual(stocks.map(\.change), [nil])
        XCTAssertEqual(stocks.map(\.changePercent), [nil])
    }
}
