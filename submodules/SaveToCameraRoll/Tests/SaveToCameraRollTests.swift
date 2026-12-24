import SwiftSignalKit
import TelegramCore
import XCTest
@testable import SaveToCameraRoll

final class SaveToCameraRollTests: XCTestCase {
    func testOnlyACommittedCreationReportsSuccess() {
        for requested in [false, true] {
            for success in [false, true] {
                for error in [nil, NSError(domain: "Photos", code: 1)] {
                    var events: [String] = []
                    var finish: ((Bool, Error?) -> Void)?
                    let subscriber = Subscriber<Float, SaveToCameraRollError>(next: { value in
                        XCTAssertEqual(value, 1.0)
                        events.append("saved")
                    }, error: { _ in
                        events.append("error")
                    }, completed: {
                        events.append("completed")
                    })
                    savePhotoLibraryAsset(subscriber: subscriber, pending: Atomic(value: true), create: { requested }, cleanup: {
                        events.append("cleanup")
                    }, performChanges: { changes, completion in
                        changes()
                        finish = completion
                    })

                    XCTAssertTrue(events.isEmpty)
                    finish?(success, error)
                    XCTAssertEqual(events, requested && success && error == nil ? ["cleanup", "saved", "completed"] : ["cleanup", "error"])
                }
            }
        }
    }

    func testFailedVideoImportKeepsTheOriginalAvailableForExport() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bytes = Data([1, 2, 3])
        try bytes.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let data = EngineMediaResource.ResourceData(path: source.path, availableSize: Int64(bytes.count), isComplete: true)
        var export: EngineMediaResource.PlaintextLease?
        let subscriber = Subscriber<Float, SaveToCameraRollError>(next: { _ in
            XCTFail("A rejected video cannot report success")
        }, error: { error in
            if case let .failed(_, _, videos) = error {
                export = videos.first
            }
        }, completed: {
            XCTFail("A rejected video cannot complete successfully")
        })

        var finish: ((Bool, Error?) -> Void)?
        do {
            let file = try XCTUnwrap(data.lease(fileName: "original.mp4"))
            savePhotoLibraryAsset(subscriber: subscriber, pending: Atomic(value: true), failure: .failed(videos: [file]), create: { true }, performChanges: { changes, completion in
                changes()
                finish = completion
            })
        }
        try FileManager.default.removeItem(at: source)
        finish?(false, NSError(domain: "PHPhotosErrorDomain", code: 3302))
        finish = nil

        let file = try XCTUnwrap(export)
        defer { file.release() }
        XCTAssertEqual(file.url.lastPathComponent, "original.mp4")
        XCTAssertEqual(try Data(contentsOf: file.url), bytes)
    }

    func testDownloadCompletionWithoutAResourceIsNotASave() {
        for source in [Signal<(FetchMediaDataState, Bool), NoError>.complete(), .single((.progress(1.0), false))] {
            var failed = false
            let _ = cameraRollResource(source).start(error: { _ in
                failed = true
            }, completed: {
                XCTFail("A download without a complete resource cannot be imported")
            })
            XCTAssertTrue(failed)
        }
    }

    func testOnlyTheFirstCompleteFileStartsAnImport() {
        let partial = EngineMediaResource.ResourceData(path: "partial", availableSize: 1, isComplete: false)
        let file = EngineMediaResource.ResourceData(path: "video.mp4", availableSize: 2, isComplete: true)
        let source = Signal<(FetchMediaDataState, Bool), NoError>.single((.data(partial), false))
        |> then(.single((.data(file), false)))
        |> then(.single((.progress(1.0), false)))
        |> then(.single((.data(file), false)))
        var files = 0
        let _ = cameraRollResource(source).start(next: { state, _ in
            guard case let .data(data) = state, data === file else {
                return XCTFail("Unexpected incomplete data or late progress")
            }
            files += 1
        }, error: { _ in
            XCTFail("A complete resource was delivered")
        })
        XCTAssertEqual(files, 1)
    }

    func testConcurrentProgressCannotReplaceTheCompleteFile() throws {
        let file = EngineMediaResource.ResourceData(path: "video.mp4", availableSize: 2, isComplete: true)
        var input: Subscriber<(FetchMediaDataState, Bool), NoError>?
        let source = Signal<(FetchMediaDataState, Bool), NoError> { subscriber in
            input = subscriber
            return EmptyDisposable
        }
        var completed = false
        let disposable = cameraRollResource(source).start(next: { state, _ in
            guard case .data = state, let input else {
                return XCTFail("Progress after the file would cancel the pending import")
            }
            // Force the status callback to run while take(until:) is forwarding the file.
            let sent = DispatchSemaphore(value: 0)
            Queue.concurrentDefaultQueue().async {
                input.putNext((.progress(1.0), false))
                sent.signal()
            }
            XCTAssertEqual(sent.wait(timeout: .now() + 2.0), .success)
        }, error: { _ in
            XCTFail("The resource was complete")
        }, completed: {
            completed = true
        })
        defer { disposable.dispose() }
        try XCTUnwrap(input).putNext((.data(file), false))
        XCTAssertTrue(completed)
    }

    func testExportNamesStayUniqueAfterLeasing() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let data = EngineMediaResource.ResourceData(path: source.path, availableSize: 1, isComplete: true)
        var names = Set<String>()
        var actualNames = Set<String>()
        func exportName(_ name: String) throws -> String {
            let candidate = cameraRollVideoName(name, usedNames: &names)
            let file = try XCTUnwrap(data.lease(fileName: candidate))
            defer { file.release() }
            let actual = file.url.lastPathComponent
            XCTAssertEqual(actual, candidate)
            XCTAssertTrue(actualNames.insert(actual.lowercased()).inserted, "Duplicate export name: \(actual)")
            return actual
        }

        XCTAssertEqual(try exportName("test:1.mp4"), "test_1.mp4")
        XCTAssertEqual(try exportName("test_1.mp4"), "test_1 (2).mp4")
        XCTAssertEqual(try exportName(" TEST_1.mp4"), "TEST_1 (3).mp4")
        for (stem, ext) in [
            (String(repeating: "a", count: 210), ".mp4"),
            (String(repeating: "影", count: 100), ".mov"),
            ("a" + String(repeating: "\u{301}", count: 101), ".mp4")
        ] {
            XCTAssertTrue(try exportName(stem + ext).hasSuffix(ext))
            XCTAssertTrue(try exportName(stem + ext).hasSuffix(" (2)" + ext))
        }
    }

    func testBatchWaitsForEveryItemAndOffersOnlyRejectedVideosInOrder() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1, 2, 3]).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let data = EngineMediaResource.ResourceData(path: source.path, availableSize: 3, isComplete: true)
        var names = Set<String>()
        let files = try [nil, "Video.mp4", "other.mp4"].map { name in
            return try XCTUnwrap(data.lease(fileName: cameraRollVideoName(name, usedNames: &names)))
        }
        defer { files.forEach { $0.release() } }
        XCTAssertEqual(files.map { $0.url.lastPathComponent }, ["video.mp4", "Video (2).mp4", "other.mp4"])

        for sequential in [true, false] {
            for mask in 0 ..< 8 {
                let rejected = files.indices.filter { mask & (1 << $0) != 0 }
                var subscribers: [Int: Subscriber<Float, SaveToCameraRollError>] = [:]
                let saves = files.indices.map { index in
                    return Signal<Float, SaveToCameraRollError> { subscriber in
                        subscribers[index] = subscriber
                        return EmptyDisposable
                    }
                }
                var events: [String] = []
                let disposable = cameraRollBatch(saves, sequential: sequential).start(next: { value in
                    if value == 1.0 {
                        events.append("saved")
                    }
                }, error: { error in
                    guard case let .failed(count, total, videos) = error else {
                        return XCTFail("Unexpected access denial")
                    }
                    XCTAssertEqual(count, rejected.count)
                    XCTAssertEqual(total, files.count)
                    XCTAssertEqual(videos.map(\.url), rejected.map { files[$0].url })
                    events.append("failed")
                }, completed: {
                    events.append("completed")
                })
                for index in sequential ? [0, 1, 2] : [2, 0, 1] {
                    XCTAssertTrue(events.isEmpty)
                    XCTAssertEqual(subscribers.count, sequential ? index + 1 : files.count)
                    let item = try XCTUnwrap(subscribers[index])
                    if rejected.contains(index) {
                        item.putError(.failed(videos: [files[index]]))
                    } else {
                        item.putNext(1.0)
                        item.putCompletion()
                    }
                }
                XCTAssertEqual(events, rejected.isEmpty ? ["saved", "completed"] : ["failed"])
                disposable.dispose()
            }
        }
    }

    func testDenialOrCancellationStopsTheBatch() {
        for sequential in [true, false] {
            for denied in [true, false] {
                var subscribers: [Subscriber<Float, SaveToCameraRollError>] = []
                let item = Signal<Float, SaveToCameraRollError> { subscriber in
                    subscribers.append(subscriber)
                    return EmptyDisposable
                }
                var errors = 0
                let disposable = cameraRollBatch([item, item], sequential: sequential).start(error: { error in
                    guard case .accessDenied = error else {
                        return XCTFail("Access denial must not offer export")
                    }
                    errors += 1
                }, completed: {
                    XCTFail("The batch was stopped")
                })
                if denied {
                    subscribers.first?.putError(.accessDenied)
                } else {
                    disposable.dispose()
                }
                for subscriber in subscribers {
                    subscriber.putNext(1.0)
                    subscriber.putCompletion()
                }
                XCTAssertEqual(subscribers.count, sequential ? 1 : 2)
                XCTAssertEqual(errors, denied ? 1 : 0)
                disposable.dispose()
            }
        }
    }

    func testCancelBeforeAuthorizationSkipsPreparation() {
        var authorize: ((Bool) -> Void)?
        let access = Signal<Bool, NoError> { subscriber in
            authorize = subscriber.putNext
            return EmptyDisposable
        }
        let disposable = cameraRollImport(access: access) { _, _ in
            XCTFail("Cancelled while waiting for Photos access")
        }.start()
        disposable.dispose()
        authorize?(true)
    }

    func testCancelDuringPreparationOrAfterSubmissionStillCleansUp() throws {
        for beforeSubmission in [true, false] {
            var submit: (() -> Void)?
            var finish: ((Bool, Error?) -> Void)?
            var cleanups = 0
            let signal = cameraRollImport(access: .single(true)) { subscriber, pending in
                submit = {
                    savePhotoLibraryAsset(subscriber: subscriber, pending: pending, create: { true }, cleanup: {
                        cleanups += 1
                    }, performChanges: { changes, completion in
                        changes()
                        finish = completion
                    })
                }
            }
            let disposable = signal.start(next: { _ in XCTFail() }, error: { _ in XCTFail() }, completed: { XCTFail() })
            if beforeSubmission {
                disposable.dispose()
            }
            try XCTUnwrap(submit)()
            XCTAssertEqual(finish == nil, beforeSubmission)
            disposable.dispose()
            finish?(true, nil)
            XCTAssertEqual(cleanups, 1)
        }
    }
}
