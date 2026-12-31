import XCTest
import SwiftUI

@testable import ViewInspector

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
class EnvironmentObjectInjectionTests: XCTestCase {
    
    @MainActor
    func testEnvironmentObjectMemoryLayout() throws {
        typealias RealType = EnvironmentObject<TestEnvObject1>
        XCTAssertEqual(MemoryLayout<RealType>.size, EnvObject.structSize)
        var sut = RealType.init()
        withUnsafeMutableBytes(of: &sut, { bytes in
            let rawPointer = bytes.baseAddress! + EnvObject.seedOffset
            rawPointer.assumingMemoryBound(to: Int.self).pointee = 42
        })
        let seed2 = try Inspector.attribute(label: "_seed", value: sut, type: Int.self)
        XCTAssertEqual(seed2, 42)
    }
    
    func testEnvironmentObjectForgery() throws {
        let obj = TestEnvObject1()
        let forgery = EnvObject.Forgery(object: obj)
        let sut = unsafeBitCast(forgery, to: EnvironmentObject<TestEnvObject1>.self)
        let seed = try Inspector.attribute(label: "_seed", value: sut, type: Int.self)
        XCTAssertEqual(seed, 0)
        let store = try Inspector.attribute(label: "_store", value: sut, type: TestEnvObject1?.self)
        XCTAssertEqual(store?.value1, obj.value1)
    }
    
    @MainActor
    func testDirectEnvironmentObjectInjection() throws {
        let obj1 = TestEnvObject1()
        let obj2 = TestEnvObject2()
        var sut = EnvironmentObjectInnerView()
        sut = EnvironmentInjection.inject(environmentObject: obj1, into: sut)
        sut = EnvironmentInjection.inject(environmentObject: obj2, into: sut)
        XCTAssertEqual(try sut.inspect().find(ViewType.Text.self).string(), "env_true")
    }
    
    @MainActor
    func testEnvironmentObjectInjectionDuringSyncInspection() throws {
        let obj1 = TestEnvObject1()
        let obj2 = TestEnvObject2()
        let sut = EnvironmentObjectOuterView()
            .environmentObject(obj1)
            .environmentObject(obj2)
        XCTAssertNoThrow(try sut.inspect().find(text: "env_true"))
        try sut.inspect().find(button: "Flag").tap()
        XCTAssertNoThrow(try sut.inspect().find(text: "env_false"))
        XCTAssertEqual(try sut.inspect().findAll(ViewType.Text.self).first?.string(), "env_false")
    }
    
    @MainActor
    func testEnvironmentObjectInjectionOnDidAppearInspection() throws {
        let obj1 = TestEnvObject1()
        let obj2 = TestEnvObject2()
        var sut = EnvironmentObjectOuterView()
        let exp = sut.on(\.didAppear) { view in
            XCTAssertNoThrow(try view.find(text: "env_true"))
            try view.find(button: "Flag").tap()
            XCTAssertNoThrow(try view.find(text: "env_false"))
        }
        ViewHosting.host(view: sut.environmentObject(obj1).environmentObject(obj2))
        defer { ViewHosting.expel() }
        wait(for: [exp], timeout: 0.5)
    }
    
    @MainActor
    func testEnvironmentObjectInjectionDuringAsyncInspection() throws {
        let obj1 = TestEnvObject1()
        let obj2 = TestEnvObject2()
        let sut = EnvironmentObjectOuterView()
        let exp1 = sut.inspection.inspect { view in
            XCTAssertNoThrow(try view.find(text: "env_true"))
            try view.find(button: "Flag").tap()
            XCTAssertNoThrow(try view.find(text: "env_false"))
        }
        let exp2 = sut.inspection.inspect(after: 0.1) { view in
            XCTAssertNoThrow(try view.find(text: "env_false"))
            try view.find(button: "Flag").tap()
            XCTAssertNoThrow(try view.find(text: "env_true"))
        }
        ViewHosting.host(view: sut.environmentObject(obj1).environmentObject(obj2))
        defer { ViewHosting.expel() }
        wait(for: [exp1, exp2], timeout: 0.5)
    }
    
    @MainActor
    func testMissingEnvironmentObjectErrorForView() throws {
        var sut = EnvironmentObjectInnerView()
        XCTAssertThrows(try sut.inspect().find(ViewType.Text.self),
            """
            Search did not find a match. Possible blockers: EnvironmentObjectInnerView is \
            missing EnvironmentObjects: [\"obj2: TestEnvObject2\", \"obj1: TestEnvObject1\"]
            """)
        sut = EnvironmentInjection.inject(environmentObject: TestEnvObject1(), into: sut)
        XCTAssertThrows(try sut.inspect().find(ViewType.Text.self),
            """
            Search did not find a match. Possible blockers: EnvironmentObjectInnerView is \
            missing EnvironmentObjects: [\"obj2: TestEnvObject2\"]
            """)
    }

    @MainActor
    func testInjectionWithOptionalStructInStateDoesNotCrash() throws {
        let store = TestEnvObject1()
        for iteration in 0..<200 {
            _ = zeroStack()
            let sut = Repro456View().environmentObject(store)
            let text = try sut.inspect().find(ViewType.Text.self).string()
            XCTAssertEqual(text, "none_env", "iteration \(iteration)")
            let actual = try sut.inspect().find(Repro456View.self).actualView()
            XCTAssertIdentical(actual.store, store)
        }
    }

    @MainActor
    func testInjectionSkipsZeroByteLookAlikes() throws {
        let obj1 = TestEnvObject1()
        let obj2 = TestEnvObject2()
        var sut = ZeroByteLookAlikeView()
        sut = EnvironmentInjection.inject(environmentObject: obj1, into: sut)
        sut = EnvironmentInjection.inject(environmentObject: obj2, into: sut)
        XCTAssertEqual(sut.leadingZeros.0, 0)
        XCTAssertEqual(sut.leadingZeros.1, 0)
        XCTAssertEqual(sut.middleZeros.0, 0)
        XCTAssertEqual(sut.middleZeros.1, 0)
        XCTAssertEqual(sut.trailingZeros.0, 0)
        XCTAssertEqual(sut.trailingZeros.1, 0)
        XCTAssertNil(sut.closure)
        XCTAssertEqual(try sut.inspect().find(ViewType.Text.self).string(), "env_true_none")
    }

    @MainActor
    func testInjectionInGenericAndConstrainedViews() throws {
        let store = TestEnvObject1()
        for _ in 0..<50 {
            _ = zeroStack()
            let generic = GenericRepro456View<Repro456Message>().environmentObject(store)
            XCTAssertEqual(try generic.inspect().find(ViewType.Text.self).string(), "none_env")
            let constrained = ConstrainedRepro456View<Repro456Item>().environmentObject(store)
            XCTAssertEqual(try constrained.inspect().find(ViewType.Text.self).string(), "none_env")
            let genericStore = GenericStoreRepro456View<TestEnvObject1>().environmentObject(store)
            XCTAssertEqual(try genericStore.inspect().find(ViewType.Text.self).string(), "none_env")
        }
    }

    @MainActor
    func testInjectionIntoMultiplePropertiesOfSameType() throws {
        let obj1 = TestEnvObject1()
        let sut = DuplicateEnvironmentObjectView().environmentObject(obj1)
        let actual = try sut.inspect().find(DuplicateEnvironmentObjectView.self).actualView()
        XCTAssertIdentical(actual.first, obj1)
        XCTAssertIdentical(actual.second, obj1)
        XCTAssertEqual(try sut.inspect().find(ViewType.Text.self).string(), "env_env")
    }

    @MainActor
    func testInjectionDoesNotOverwritePopulatedEnvironmentObject() throws {
        let existing = TestEnvObject1()
        existing.value1 = "existing"
        let replacement = TestEnvObject1()
        replacement.value1 = "replacement"
        var sut = Repro456View()
        sut = EnvironmentInjection.inject(environmentObject: existing, into: sut)
        sut = EnvironmentInjection.inject(environmentObject: replacement, into: sut)
        XCTAssertIdentical(sut.store, existing)
        XCTAssertEqual(sut.store.value1, "existing")
    }

    @MainActor
    func testInjectionInModifierWithOptionalStructInState() throws {
        let store = TestEnvObject1()
        _ = zeroStack()
        let sut = Text("content")
            .modifier(ModifierWithOptionalState())
            .environmentObject(store)
        XCTAssertEqual(try sut.inspect().find(text: "none_env").string(), "none_env")
    }

    @MainActor
    func testInjectionSkipsCustomReflectableAndBoxedWrappers() throws {
        let store = TestEnvObject1()
        let custom = CustomReflectableEnvObjectView()
        let customResult = EnvironmentInjection.inject(environmentObject: store, into: custom)
        XCTAssertEqual(customResult.zeros.0, 0)
        XCTAssertEqual(customResult.zeros.1, 0)

        let boxed = BoxedEnvironmentObjectView()
        let boxedResult = EnvironmentInjection.inject(environmentObject: store, into: boxed)
        XCTAssertIdentical(boxedResult.store, store)
        XCTAssertTrue(boxedResult.boxed is EnvironmentObject<TestEnvObject1>)
        XCTAssertNil(try Inspector.attribute(label: "_store", value: boxedResult.boxed, type: TestEnvObject1?.self))
        let optionalWrapper = try XCTUnwrap(boxedResult.optionalWrapper)
        XCTAssertNil(try Inspector.attribute(label: "_store", value: optionalWrapper, type: TestEnvObject1?.self))
    }

    @MainActor
    func testInjectedEnvironmentObjectIsReleased() throws {
        weak var weakStore: TestEnvObject1?
        try {
            let store = TestEnvObject1()
            weakStore = store
            var sut = Repro456View()
            sut = EnvironmentInjection.inject(environmentObject: store, into: sut)
            XCTAssertEqual(try sut.inspect().find(ViewType.Text.self).string(), "none_env")
        }()
        XCTAssertNil(weakStore)
    }
}

// MARK: -

@inline(never)
private func zeroStack(_ depth: Int = 256) -> Int {
    var buffer: (UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64,
                 UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64,
                 UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64,
                 UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64) =
        (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
         0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    let sum = withUnsafeBytes(of: &buffer) { Int($0[0]) }
    return depth == 0 ? sum : sum + zeroStack(depth - 1)
}

private final class Repro456Sender {}

private struct Repro456Message {
    let id: String
    let conversationId: String
    let senderId: String
    let sender: Repro456Sender
    let body: String
    let threadId: String?
    let replyCount: Int
    let mentions: [String]?
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let editedAt: Date?
    let reactions: [String]?
    let attachments: [String]?
    let translations: [String: String]?
    let translationsReadyAt: Date?
}

private struct Repro456Item: Identifiable, Equatable {
    let id: Int
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct Repro456View: View {
    @EnvironmentObject var store: TestEnvObject1
    @State private var picked: Repro456Message?

    var body: some View {
        Text("\(picked == nil ? "none" : "some")_\(store.value1)")
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct ZeroByteLookAlikeView: View {
    var leadingZeros: (UInt64, UInt64) = (0, 0)
    @EnvironmentObject var obj1: TestEnvObject1
    var middleZeros: (UInt64, UInt64) = (0, 0)
    @State private var picked: Repro456Message?
    @EnvironmentObject var obj2: TestEnvObject2
    var closure: (() -> Void)?
    var trailingZeros: (UInt64, UInt64) = (0, 0)

    var body: some View {
        Text(obj1.value1 + "_\(obj2.value2)_" + (picked == nil ? "none" : "some"))
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct GenericRepro456View<Payload>: View {
    var leadingByte: Int8 = 0
    @EnvironmentObject var store: TestEnvObject1
    @State private var picked: Payload?

    var body: some View {
        Text("\(picked == nil ? "none" : "some")_\(store.value1)")
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct ConstrainedRepro456View<Payload: Identifiable & Equatable>: View {
    @EnvironmentObject var store: TestEnvObject1
    @State private var picked: Payload?

    var body: some View {
        Text("\(picked == nil ? "none" : "some")_\(store.value1)")
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct GenericStoreRepro456View<Store: ObservableObject>: View {
    @EnvironmentObject var store: Store
    @State private var picked: Repro456Message?

    var body: some View {
        let value = (store as? TestEnvObject1)?.value1 ?? "other"
        Text("\(picked == nil ? "none" : "some")_\(value)")
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct DuplicateEnvironmentObjectView: View {
    @EnvironmentObject var first: TestEnvObject1
    @State private var picked: Repro456Message?
    @EnvironmentObject var second: TestEnvObject1

    var body: some View {
        Text("\(first.value1)_\(second.value1)")
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct ModifierWithOptionalState: ViewModifier {
    @EnvironmentObject var store: TestEnvObject1
    @State private var picked: Repro456Message?

    func body(content: Self.Content) -> some View {
        VStack {
            Text("\(picked == nil ? "none" : "some")_\(store.value1)")
            content
        }
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct CustomReflectableEnvObjectView: CustomReflectable {
    var zeros: (UInt64, UInt64) = (0, 0)
    var customMirror: Mirror {
        Mirror(self, children: ["zeros": EnvironmentObject<TestEnvObject1>()])
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct BoxedEnvironmentObjectView: View {
    var boxed: Any = EnvironmentObject<TestEnvObject1>()
    var optionalWrapper: EnvironmentObject<TestEnvObject1>? = EnvironmentObject()
    @EnvironmentObject var store: TestEnvObject1

    var body: some View {
        Text(store.value1)
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private class TestEnvObject1: ObservableObject {
    @Published var value1 = "env"
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private class TestEnvObject2: ObservableObject {
    @Published var value2 = true
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct EnvironmentObjectInnerView: View {
    
    private var iVar1: Int8 = 0
    private var iVar2: Int16 = 0
    @EnvironmentObject var obj2: TestEnvObject2
    private var iVar3: Int32 = 0
    @EnvironmentObject var obj1: TestEnvObject1
    @State var flag: Bool = false
    private var iVar4: Bool = false
    
    var body: some View {
        VStack {
            Text(obj1.value1 + "_\(obj2.value2)")
            Button("Flag", action: { self.obj2.value2.toggle() })
        }
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct EnvironmentObjectOuterView: View {
    
    private var iVar1: Bool = false
    @EnvironmentObject var obj1: TestEnvObject1
    private var iVar2: Int8 = 0
    @EnvironmentObject var obj2: TestEnvObject2
    var didAppear: ((Self) -> Void)?
    let inspection = Inspection<Self>()
    
    var body: some View {
        EnvironmentObjectInnerView()
            .modifier(EnvironmentObjectViewModifier())
            .onAppear { self.didAppear?(self) }
            .onReceive(inspection.notice) { self.inspection.visit(self, $0) }
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 13.0, *)
private struct EnvironmentObjectViewModifier: ViewModifier {
    private var iVar1: Bool = false
    @EnvironmentObject var obj2: TestEnvObject2
    @EnvironmentObject var obj1: TestEnvObject1
    private var iVar2: Int8 = 0
    
    func body(content: Self.Content) -> some View {
        VStack {
            Text(obj1.value1 + "+\(obj2.value2)")
            content
        }
    }
}
