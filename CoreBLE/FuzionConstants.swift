import CoreBluetooth

enum FuzionConstants {
    static let localName = "Smart bed 00CB2E"
    static let service = CBUUID(string: "09d23fae-90e6-44c2-95b6-0b3d0f1abf25")
    static let bamkey = CBUUID(string: "421e00f3-ae76-4c49-ab6e-39e4df4a5333")
    static let auth = CBUUID(string: "8d4675a5-b5fa-42b2-b587-0ee71c46b709")
    static let transferInfo = CBUUID(string: "e8d06e2a-c987-48f8-93a8-4d18d56b4337")
    static let bulk = CBUUID(string: "0ec9a5a3-8ac3-4582-92f3-1666421f323d")
    static let telemetryA = CBUUID(string: "c1db6a7b-870c-47f1-9746-758c32aaac77")
    static let telemetryB = CBUUID(string: "015c6ec6-23c1-4614-b451-65465b06fbb7")
    static let telemetryC = CBUUID(string: "b141a892-3815-4206-8116-bb052ff5ab82")
    static let notifyCharacteristics = [telemetryA, bulk, bamkey, telemetryB, telemetryC]
    static let allCharacteristics = [auth, transferInfo] + notifyCharacteristics
}
