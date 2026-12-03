import UIKit
import Flutter
#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26.0, *)
@Generable
private struct LocalDiaryCorrection {
  @Guide(description: "The corrected Japanese diary in plain text without furigana markup.")
  var corrected: String

  @Guide(description: "Two short sentences explaining the correction in the requested language.")
  var reason: String

  @Guide(description: "Dictionary forms of Japanese words from the diary.", .maximumCount(3))
  var terms: [String]

  @Guide(description: "Original diary unchanged except for [Kanji](reading) on Japanese kanji. Use hiragana for readings.")
  var originalFurigana: String?

  @Guide(description: "Corrected diary unchanged except for [Kanji](reading) on Japanese kanji. Use hiragana for readings.")
  var correctedFurigana: String?
}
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
    let arguments = call.arguments as? [String: Any]
    let language = arguments?["language"] as? String ?? "en"
    switch call.method {
    case "availability":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *) {
        result(localDiaryAvailability(language: language))
        return
      }
      #endif
      result("unavailable")
    case "correct":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *), let prompt = arguments?["prompt"] as? String {
        guard localDiaryAvailability(language: language) == "available" else {
          let code = SystemLanguageModel.default.isAvailable
            ? "local_ai_unsupported_language" : "local_ai_unavailable"
          result(FlutterError(code: code, message: nil, details: nil))
          return
        }
        let structuredPrompt = arguments?["structuredPrompt"] as? String
        Task { @MainActor in
          do {
            let session = LanguageModelSession(model: SystemLanguageModel.default)
            if let structuredPrompt {
              let reply = try await session.respond(
                to: structuredPrompt, generating: LocalDiaryCorrection.self
              )
              var response: [String: Any] = [
                "corrected": reply.content.corrected,
                "reason": reply.content.reason,
                "terms": reply.content.terms,
              ]
              if let originalFurigana = reply.content.originalFurigana {
                response["originalFurigana"] = originalFurigana
              }
              if let correctedFurigana = reply.content.correctedFurigana {
                response["correctedFurigana"] = correctedFurigana
              }
              result(response)
            } else {
              let reply = try await session.respond(to: prompt)
              result(reply.content)
            }
          } catch {
            result(FlutterError(
              code: localDiaryErrorCode(error), message: nil, details: (error as NSError).code
            ))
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

  #if canImport(FoundationModels)
  @available(iOS 26.0, *)
  private func localDiaryErrorCode(_ error: Error) -> String {
    #if targetEnvironment(simulator)
    if simulatorModelServiceFailed(error as NSError, remainingDepth: 4) {
      return "local_ai_simulator_unavailable"
    }
    #endif
    guard let error = error as? LanguageModelSession.GenerationError else {
      return "local_ai_failed"
    }
    switch error {
    case .assetsUnavailable:
      return "local_ai_unavailable"
    case .unsupportedLanguageOrLocale:
      return "local_ai_unsupported_language"
    case .exceededContextWindowSize:
      return "local_ai_input_too_long"
    case .rateLimited, .concurrentRequests:
      return "local_ai_busy"
    case .guardrailViolation, .refusal:
      return "local_ai_rejected"
    case .unsupportedGuide, .decodingFailure:
      return "local_ai_invalid_response"
    @unknown default:
      return "local_ai_failed"
    }
  }

  #if targetEnvironment(simulator)
  private func simulatorModelServiceFailed(_ error: NSError, remainingDepth: Int) -> Bool {
    if error.domain == "ModelManagerServices.ModelManagerError" && error.code == 1026 {
      return true
    }
    guard remainingDepth > 0 else { return false }
    var underlying = error.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError] ?? []
    if let single = error.userInfo[NSUnderlyingErrorKey] as? NSError {
      underlying.append(single)
    }
    return underlying.contains {
      simulatorModelServiceFailed($0, remainingDepth: remainingDepth - 1)
    }
  }
  #endif

  @available(iOS 26.0, *)
  private func localDiaryAvailability(language: String) -> String {
    let model = SystemLanguageModel.default
    switch model.availability {
    case .available:
      return model.supportsLocale(Locale(identifier: "ja")) &&
        model.supportsLocale(Locale(identifier: language)) ? "available" : "unavailable"
    case .unavailable(.modelNotReady):
      return "downloading"
    case .unavailable(.appleIntelligenceNotEnabled):
      return "disabled"
    default:
      return "unavailable"
    }
  }
  #endif

  // URL 스킴 처리 (카카오 로그인 등 외부 라이브러리 연동용 기본 유지)
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey : Any] = [:]
  ) -> Bool {
    return super.application(app, open: url, options: options)
  }
}
