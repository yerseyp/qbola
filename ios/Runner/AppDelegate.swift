import Flutter
import UIKit
import Security

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "QbolaPlatformBridge") {
      PlatformBridgeHandler.register(with: registrar)
    }
  }
}

/// Canal `com.qbola/platform` (P1.6) sobre el Keychain.
///
/// Implementa el puerto `PlatformBridge` guardando el secreto (la DMK) como un
/// `kSecClassGenericPassword` con accesibilidad `AfterFirstUnlockThisDeviceOnly`.
/// El Secure Enclave queda como mejora futura (DTO-K9).
/// Ver `docs/p1-6-keystore-hardware.md`.
final class PlatformBridgeHandler {
  private static let channelName = "com.qbola/platform"
  private static let service = "com.qbola.dmk"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      handle(call, result: result)
    }
  }

  private static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isHardwareBackedStorageAvailable":
      // El Keychain siempre está disponible en iOS; el custodia vía Secure
      // Enclave es una mejora futura, no se afirma aquí.
      result(true)

    case "wrapKey":
      guard let args = call.arguments as? [String: Any],
            let typed = args["key"] as? FlutterStandardTypedData,
            let alias = args["alias"] as? String else {
        result(FlutterError(code: "KEYSTORE_ERROR", message: "wrapKey requiere key y alias", details: nil))
        return
      }
      deleteItem(account: alias)
      var query = baseQuery(account: alias)
      query[kSecValueData as String] = typed.data
      query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      let status = SecItemAdd(query as CFDictionary, nil)
      if status == errSecSuccess {
        result(alias)
      } else {
        result(FlutterError(code: "KEYSTORE_ERROR", message: "SecItemAdd falló (\(status))", details: nil))
      }

    case "unwrapKey":
      guard let args = call.arguments as? [String: Any],
            let handle = args["handle"] as? String else {
        result(FlutterError(code: "KEYSTORE_ERROR", message: "unwrapKey requiere handle", details: nil))
        return
      }
      var query = baseQuery(account: handle)
      query[kSecReturnData as String] = kCFBooleanTrue
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &item)
      if status == errSecItemNotFound {
        result(nil)
      } else if status == errSecSuccess, let data = item as? Data {
        result(FlutterStandardTypedData(bytes: data))
      } else {
        result(FlutterError(code: "KEYSTORE_ERROR", message: "SecItemCopyMatching falló (\(status))", details: nil))
      }

    case "deleteKey":
      guard let args = call.arguments as? [String: Any],
            let handle = args["handle"] as? String else {
        result(FlutterError(code: "KEYSTORE_ERROR", message: "deleteKey requiere handle", details: nil))
        return
      }
      deleteItem(account: handle)
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func baseQuery(account: String) -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }

  private static func deleteItem(account: String) {
    SecItemDelete(baseQuery(account: account) as CFDictionary)
  }
}
