import UIKit
import Flutter
#if canImport(FoundationModels)
import FoundationModels
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    
    GeneratedPluginRegistrant.register(with: self)
    
    // MethodChannel을 통해 flavor 정보를 Flutter로 전달
    let controller = window?.rootViewController as? FlutterViewController
    let flavorChannel = FlutterMethodChannel(
      name: "com.lingorithm.kakikaki/meta",
      binaryMessenger: controller!.binaryMessenger
    )
    
    flavorChannel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
      switch call.method {
      case "getFlavor":
        // Bundle의 APP_FLAVOR 설정값 가져오기
        let flavor = Bundle.main.infoDictionary?["APP_FLAVOR"] as? String ?? "dev"
        result(flavor)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    
    if let controller {
      let localDiaryChannel = FlutterMethodChannel(
        name: "com.lingorithm.kakikaki/local-diary-ai",
        binaryMessenger: controller.binaryMessenger
      )
      localDiaryChannel.setMethodCallHandler(handleLocalDiaryAI)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func handleLocalDiaryAI(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "availability":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable,
         SystemLanguageModel.default.supportsLocale(Locale(identifier: "ja")) {
        result("available")
        return
      }
      #endif
      result("unavailable")
    case "correct":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable,
         let arguments = call.arguments as? [String: Any],
         let prompt = arguments["prompt"] as? String {
        Task { @MainActor in
          do {
            let session = LanguageModelSession()
            let reply = try await session.respond(to: prompt)
            result(reply.content)
          } catch {
            result(FlutterError(code: "local_correction_failed", message: nil, details: nil))
          }
        }
        return
      }
      #endif
      result(FlutterError(code: "local_ai_unavailable", message: nil, details: nil))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // URL 스킴 처리 (카카오 로그인 등 외부 라이브러리 연동용 기본 유지)
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey : Any] = [:]
  ) -> Bool {
    return super.application(app, open: url, options: options)
  }
}