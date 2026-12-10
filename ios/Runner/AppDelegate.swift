import UIKit
import Flutter
#if canImport(FoundationModels)
import BackgroundTasks
import FoundationModels
import os

@available(iOS 26.0, *)
@Generable
private struct LocalDiarySpellingFeedback {
  @Guide(description: "The exact changed excerpt from the original diary, without furigana.")
  var original: String

  @Guide(description: "The exact replacement in the corrected diary, without furigana.")
  var corrected: String

  @Guide(description: "A short explanation of this change in the requested language.")
  var reason: String
}

@available(iOS 26.0, *)
@Generable
private enum LocalDiaryRecommendationType: String {
  case word
  case grammar
}

@available(iOS 26.0, *)
@Generable
private struct LocalDiaryRecommendation {
  var type: LocalDiaryRecommendationType

  @Guide(description: "A Japanese dictionary headword or a canonical grammar pattern starting with 〜.")
  var word: String

  @Guide(description: "The hiragana reading.")
  var reading: String

  @Guide(description: "A lowercase part-of-speech code. Use etc for grammar.")
  var pos: String
}

@available(iOS 26.0, *)
@Generable
private struct LocalDiaryCorrection {
  @Guide(description: "The corrected Japanese diary in plain text without furigana markup.")
  var corrected: String

  @Guide(description: "Two short sentences explaining the correction in the requested language.")
  var reason: String

  @Guide(description: "Original diary unchanged except for [Kanji](reading) on Japanese kanji. Use hiragana for readings.")
  var originalFurigana: String?

  @Guide(description: "Corrected diary unchanged except for [Kanji](reading) on Japanese kanji. Use hiragana for readings.")
  var correctedFurigana: String?

  @Guide(description: "Meaningful changes in diary order. Use an empty array if there are none.", .maximumCount(5))
  var spellingFeedback: [LocalDiarySpellingFeedback]

  @Guide(description: "Useful JLPT expressions from the corrected diary or meaning-preserving alternatives. Prefer levels in this order: N2, N3, N1, N4, N5. Use fitting N4 or N5 expressions when higher-priority ones are missing. Omit uncertain items.", .maximumCount(5))
  var recommendations: [LocalDiaryRecommendation]
}

@available(iOS 26.0, *)
@Generable
private struct LocalDiaryBasicCorrection {
  @Guide(description: "The complete corrected Japanese diary in plain text without furigana markup.")
  var corrected: String

  @Guide(description: "A short explanation in the requested language.")
  var reason: String

  @Guide(description: "Original diary unchanged except for [Kanji](reading) on Japanese kanji. Use hiragana for readings.")
  var originalFurigana: String?

  @Guide(description: "Corrected diary unchanged except for [Kanji](reading) on Japanese kanji. Use hiragana for readings.")
  var correctedFurigana: String?
}

@available(iOS 26.0, *)
@Generable
private struct LocalDiagnosticAnalysis {
  @Guide(description: "A brief probable explanation in the requested language, with uncertainty.")
  var likelyCause: String

  @Guide(description: "Up to three short, reversible checks or fixes in the requested language.")
  var recommendedFix: String
}

@available(iOS 26.0, *)
@MainActor
private final class DiaryBackgroundTasks {
  static let shared = DiaryBackgroundTasks()

  private final class Job {
    let identifier: String
    let expired = OSAllocatedUnfairLock(initialState: false)
    var task: BGContinuedProcessingTask?
    var progress: Int64 = 0
    var cancelInference: (() -> Void)?

    init(identifier: String) {
      self.identifier = identifier
    }

    func advance(to stage: Int64) {
      progress = max(progress, stage)
      task?.progress.completedUnitCount = progress
    }
  }

  private var jobs: [String: Job] = [:]

  func start(id: String, title: String, subtitle: String) -> Bool {
    #if targetEnvironment(simulator)
    return false
    #else
    guard !id.isEmpty, jobs[id] == nil, !title.isEmpty, !subtitle.isEmpty,
          UIApplication.shared.applicationState == .active,
          let bundleID = Bundle.main.bundleIdentifier else { return false }

    // A unique scheduler identifier also isolates a delayed native callback from a retry.
    let identifier = "\(bundleID).diaryCorrection.\(UUID().uuidString)"
    let scheduler = BGTaskScheduler.shared
    guard scheduler.register(forTaskWithIdentifier: identifier, using: .main, launchHandler: {
      [weak self] task in
      Task { @MainActor in
        guard let self, let continuedTask = task as? BGContinuedProcessingTask else {
          task.setTaskCompleted(success: false)
          return
        }
        self.attach(continuedTask, to: id, identifier: identifier)
      }
    }) else { return false }

    jobs[id] = Job(identifier: identifier)
    let request = BGContinuedProcessingTaskRequest(
      identifier: identifier, title: title, subtitle: subtitle
    )
    request.strategy = .fail
    do {
      try scheduler.submit(request)
      return true
    } catch {
      jobs.removeValue(forKey: id)
      return false
    }
    #endif
  }

  private func attach(_ task: BGContinuedProcessingTask, to id: String, identifier: String) {
    guard let job = jobs[id], job.identifier == identifier else {
      task.setTaskCompleted(success: false)
      return
    }
    job.task = task
    task.expirationHandler = { [weak self, expired = job.expired] in
      expired.withLock { $0 = true }
      Task { @MainActor in
        guard let self, self.jobs[id]?.identifier == identifier else { return }
        self.finish(id: id, success: false)
      }
    }
    task.progress.totalUnitCount = 3
    task.progress.completedUnitCount = job.progress
  }

  func correct(
    id: String, result: @escaping FlutterResult,
    respond: @escaping @MainActor () async -> Any
  ) {
    guard let job = jobs[id] else {
      result(interruption())
      return
    }
    guard job.cancelInference == nil else {
      result(FlutterError(code: "local_ai_busy", message: nil, details: nil))
      return
    }
    if job.expired.withLock({ $0 }) {
      finish(id: id, success: false)
      result(interruption())
      return
    }
    job.advance(to: 1)
    let inference = Task { @MainActor in
      guard !Task.isCancelled else { return }
      let response = await respond()
      guard !Task.isCancelled, self.jobs[id] === job else { return }
      if job.expired.withLock({ $0 }) {
        self.finish(id: id, success: false)
        return
      }
      job.cancelInference = nil
      if !(response is FlutterError) {
        job.advance(to: 2)
      }
      result(response)
    }
    job.cancelInference = {
      inference.cancel()
      result(self.interruption())
    }
  }

  func finish(id: String, success: Bool) {
    guard let job = jobs.removeValue(forKey: id) else { return }
    let cancelInference = job.cancelInference
    job.cancelInference = nil
    cancelInference?()
    if let task = job.task {
      task.expirationHandler = nil
      let completed = success && cancelInference == nil && !job.expired.withLock { $0 }
      if completed { job.advance(to: 3) }
      task.setTaskCompleted(success: completed)
    } else {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: job.identifier)
    }
  }

  private func interruption() -> FlutterError {
    FlutterError(code: "local_ai_background_interrupted", message: nil, details: nil)
  }
}
#endif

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
    let messenger = engineBridge.applicationRegistrar.messenger()
    // MethodChannel을 통해 flavor 정보를 Flutter로 전달
    let flavorChannel = FlutterMethodChannel(
      name: "com.lingorithm.kakikaki/meta",
      binaryMessenger: messenger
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
    
    let localDiaryChannel = FlutterMethodChannel(
      name: "com.lingorithm.kakikaki/local-diary-ai",
      binaryMessenger: messenger
    )
    localDiaryChannel.setMethodCallHandler(handleLocalDiaryAI)
  }

  @MainActor
  private func handleLocalDiaryAI(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    let language = arguments?["language"] as? String ?? "en"
    switch call.method {
    case "startDiaryBackgroundTask":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *),
         let id = arguments?["id"] as? String,
         let title = arguments?["title"] as? String,
         let subtitle = arguments?["subtitle"] as? String {
        result(DiaryBackgroundTasks.shared.start(id: id, title: title, subtitle: subtitle))
        return
      }
      #endif
      result(false)
    case "finishDiaryBackgroundTask":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *), let id = arguments?["id"] as? String {
        DiaryBackgroundTasks.shared.finish(id: id, success: arguments?["success"] as? Bool == true)
      }
      #endif
      result(nil)
    case "diagnosticsContext":
      let version = ProcessInfo.processInfo.operatingSystemVersion
      #if targetEnvironment(simulator)
      let isSimulator = true
      #else
      let isSimulator = false
      #endif
      result(["osMajor": version.majorVersion, "osMinor": version.minorVersion,
              "simulator": isSimulator])
    case "availability":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *) {
        result(localModelAvailability(language: language))
        return
      }
      #endif
      result("unsupported_device")
    case "correct", "analyzeDiagnostic":
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *), let prompt = arguments?["prompt"] as? String {
        let analyzingDiagnostic = call.method == "analyzeDiagnostic"
        let availability = localModelAvailability(
          language: language, requiresJapanese: !analyzingDiagnostic
        )
        guard availability == "available" else {
          result(FlutterError(code: "local_ai_\(availability)", message: nil, details: nil))
          return
        }
        let structuredPrompt = arguments?["structuredPrompt"] as? String
        let basicStructuredPrompt = arguments?["basicStructuredPrompt"] as? String
        let respond: @MainActor () async -> Any = {
          do {
            let session = LanguageModelSession(model: SystemLanguageModel.default)
            if analyzingDiagnostic {
              guard let structuredPrompt else {
                return try await session.respond(to: prompt).content
              }
              let reply = try await session.respond(
                to: structuredPrompt, generating: LocalDiagnosticAnalysis.self
              )
              return [
                "likelyCause": reply.content.likelyCause,
                "recommendedFix": reply.content.recommendedFix,
              ]
            } else if let structuredPrompt {
              let reply = try await session.respond(
                to: structuredPrompt, generating: LocalDiaryCorrection.self
              )
              var response: [String: Any] = [
                "corrected": reply.content.corrected,
                "reason": reply.content.reason,
                "recommendations": reply.content.recommendations.prefix(5).map { item in
                  [
                    "type": item.type.rawValue,
                    "word": item.word,
                    "reading": item.reading,
                    "pos": item.pos,
                  ]
                },
              ]
              if let originalFurigana = reply.content.originalFurigana {
                response["originalFurigana"] = originalFurigana
              }
              if let correctedFurigana = reply.content.correctedFurigana {
                response["correctedFurigana"] = correctedFurigana
              }
              if !reply.content.spellingFeedback.isEmpty {
                response["spellingFeedback"] = reply.content.spellingFeedback.prefix(5).map { note in
                  [
                    "original": note.original,
                    "corrected": note.corrected,
                    "reason": note.reason,
                  ]
                }
              }
              return response
            } else if let basicStructuredPrompt {
              let reply = try await session.respond(
                to: basicStructuredPrompt, generating: LocalDiaryBasicCorrection.self
              )
              var response: [String: Any] = [
                "corrected": reply.content.corrected,
                "reason": reply.content.reason,
              ]
              if let originalFurigana = reply.content.originalFurigana {
                response["originalFurigana"] = originalFurigana
              }
              if let correctedFurigana = reply.content.correctedFurigana {
                response["correctedFurigana"] = correctedFurigana
              }
              return response
            } else {
              let reply = try await session.respond(to: prompt)
              return reply.content
            }
          } catch {
            let nativeError = error as NSError
            let underlyingCode = self.localModelManagerCode(nativeError, remainingDepth: 4)
            var details = ["sdkCode": nativeError.code]
            if let underlyingCode {
              details["underlyingCode"] = underlyingCode
            }
            return FlutterError(
              code: self.localDiaryErrorCode(error, underlyingCode: underlyingCode),
              message: nil, details: details
            )
          }
        }
        if !analyzingDiagnostic, let backgroundTaskId = arguments?["backgroundTaskId"] as? String {
          DiaryBackgroundTasks.shared.correct(id: backgroundTaskId, result: result, respond: respond)
        } else {
          Task { @MainActor in result(await respond()) }
        }
        return
      }
      #endif
      result(FlutterError(code: "local_ai_unsupported_device", message: nil, details: nil))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  #if canImport(FoundationModels)
  @available(iOS 26.0, *)
  private func localDiaryErrorCode(_ error: Error, underlyingCode: Int?) -> String {
    #if targetEnvironment(simulator)
    if underlyingCode == 1026 {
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

  private func localModelManagerCode(_ error: NSError, remainingDepth: Int) -> Int? {
    if error.domain == "ModelManagerServices.ModelManagerError" {
      return error.code
    }
    guard remainingDepth > 0 else { return nil }
    var underlying = error.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError] ?? []
    if let single = error.userInfo[NSUnderlyingErrorKey] as? NSError {
      underlying.append(single)
    }
    for child in underlying {
      if let code = localModelManagerCode(child, remainingDepth: remainingDepth - 1) {
        return code
      }
    }
    return nil
  }

  @available(iOS 26.0, *)
  private func localModelAvailability(
    language: String, requiresJapanese: Bool = true
  ) -> String {
    let model = SystemLanguageModel.default
    switch model.availability {
    case .available:
      return (!requiresJapanese || model.supportsLocale(Locale(identifier: "ja"))) &&
        model.supportsLocale(Locale(identifier: language)) ? "available" : "unsupported_language"
    case .unavailable(.modelNotReady):
      return "model_not_ready"
    case .unavailable(.appleIntelligenceNotEnabled):
      return "disabled"
    case .unavailable(.deviceNotEligible):
      return "unsupported_device"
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
