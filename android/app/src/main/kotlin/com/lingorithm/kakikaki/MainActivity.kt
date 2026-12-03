package com.lingorithm.kakikaki

import android.os.Build
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Candidate
import com.google.mlkit.genai.prompt.Generation
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.job
import kotlinx.coroutines.launch

class MainActivity : FlutterActivity() {
    private val localAiScope = MainScope()
    private val diaryCorrections = mutableMapOf<Job, MethodChannel.Result>()
    private var isForeground = false

    private companion object {
        const val LOCAL_AI_BACKGROUND_INTERRUPTED = "local_ai_background_interrupted"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.lingorithm.kakikaki/local-diary-ai",
        ).setMethodCallHandler { call, result ->
            if (call.method == "diagnosticsContext") {
                val version = Build.VERSION.RELEASE.split(".", limit = 3)
                result.success(mapOf(
                    "osMajor" to version.firstOrNull()?.toIntOrNull(),
                    "osMinor" to version.getOrNull(1)?.toIntOrNull(),
                ))
                return@setMethodCallHandler
            }
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                if (call.method == "availability") result.success("unsupported_device")
                else result.error("local_ai_unsupported_device", null, null)
                return@setMethodCallHandler
            }

            val isDiaryCorrection = call.method == "correct"
            if (isDiaryCorrection && !isForeground) {
                result.error(LOCAL_AI_BACKGROUND_INTERRUPTED, null, null)
                return@setMethodCallHandler
            }

            val job = localAiScope.launch(start = CoroutineStart.LAZY) {
                try {
                    val model = Generation.getClient()
                    when (call.method) {
                        "availability" -> {
                            val status = when (model.checkStatus()) {
                                FeatureStatus.AVAILABLE -> "available"
                                FeatureStatus.DOWNLOADABLE -> "downloadable"
                                FeatureStatus.DOWNLOADING -> "downloading"
                                else -> "unavailable"
                            }
                            result.success(status)
                        }
                        "download" -> {
                            if (model.checkStatus() == FeatureStatus.DOWNLOADABLE) {
                                model.download().collect()
                            }
                            if (model.checkStatus() == FeatureStatus.AVAILABLE) {
                                result.success(null)
                            } else {
                                result.error("local_model_not_ready", null, null)
                            }
                        }
                        "correct", "analyzeDiagnostic" -> {
                            val prompt = call.argument<String>("prompt")
                            val status = if (prompt != null) model.checkStatus() else null
                            ensureActive()
                            if (prompt == null || status != FeatureStatus.AVAILABLE) {
                                val code = if (!isDiaryCorrection &&
                                    (status == FeatureStatus.DOWNLOADING ||
                                        status == FeatureStatus.DOWNLOADABLE)
                                ) {
                                    "local_model_not_ready"
                                } else {
                                    "local_ai_unavailable"
                                }
                                result.error(code, null, null)
                            } else {
                                val allowPartialJson =
                                    call.argument<String>("structuredPrompt") != null
                                val acceptUnspecifiedFinish = isDiaryCorrection || allowPartialJson
                                val response = model.generateContent(prompt)
                                ensureActive()
                                val complete = response.candidates.firstOrNull {
                                    it.text.isNotBlank() &&
                                        (it.finishReason == Candidate.FinishReason.STOP ||
                                            (acceptUnspecifiedFinish && it.finishReason == null))
                                }
                                // Dart validates whether the required JSON fields finished before the cutoff.
                                val partial = if (complete == null && allowPartialJson) {
                                    response.candidates.firstOrNull {
                                        it.finishReason == Candidate.FinishReason.MAX_TOKENS &&
                                            it.text.isNotBlank()
                                    }
                                } else {
                                    null
                                }
                                val text = (complete ?: partial)?.text
                                if (text == null) {
                                    result.error("local_ai_invalid_response", null, null)
                                } else {
                                    result.success(text)
                                }
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: CancellationException) {
                    throw error
                } catch (error: GenAiException) {
                    ensureActive()
                    val code = when (error.errorCode) {
                        GenAiException.ErrorCode.NOT_AVAILABLE,
                        GenAiException.ErrorCode.NOT_SUPPORTED,
                        GenAiException.ErrorCode.NEEDS_SYSTEM_UPDATE,
                        GenAiException.ErrorCode.AICORE_INCOMPATIBLE -> "local_ai_unavailable"
                        GenAiException.ErrorCode.BUSY,
                        GenAiException.ErrorCode.CANCELLED -> "local_ai_busy"
                        GenAiException.ErrorCode.BACKGROUND_USE_BLOCKED ->
                            if (isDiaryCorrection) LOCAL_AI_BACKGROUND_INTERRUPTED else "local_ai_busy"
                        GenAiException.ErrorCode.REQUEST_TOO_LARGE -> "local_ai_input_too_long"
                        GenAiException.ErrorCode.PER_APP_BATTERY_USE_QUOTA_EXCEEDED ->
                            "local_ai_device_limit"
                        GenAiException.ErrorCode.REQUEST_PROCESSING_ERROR,
                        GenAiException.ErrorCode.RESPONSE_PROCESSING_ERROR,
                        GenAiException.ErrorCode.RESPONSE_GENERATION_ERROR -> "local_ai_rejected"
                        GenAiException.ErrorCode.STRUCTURED_OUTPUT_REQUEST_ERROR,
                        GenAiException.ErrorCode.STRUCTURED_OUTPUT_RESPONSE_ERROR,
                        GenAiException.ErrorCode.STRUCTURED_OUTPUT_MAX_TOKENS_ERROR ->
                            "local_ai_invalid_response"
                        else -> "local_ai_failed"
                    }
                    result.error(code, null, error.errorCode)
                } catch (_: Exception) {
                    ensureActive()
                    result.error("local_ai_failed", null, null)
                } finally {
                    if (isDiaryCorrection) diaryCorrections.remove(coroutineContext.job)
                }
            }
            if (isDiaryCorrection) diaryCorrections[job] = result
            job.start()
        }
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
    }

    override fun onPause() {
        isForeground = false
        super.onPause()

        // Home and screen locking pause this Activity before it may stop.
        // Flutter routes share this Activity and leave diary inference running.
        val pending = diaryCorrections.toMap()
        diaryCorrections.clear()
        for ((job, result) in pending) {
            job.cancel()
            result.error(LOCAL_AI_BACKGROUND_INTERRUPTED, null, null)
        }
    }

    override fun onDestroy() {
        localAiScope.cancel()
        super.onDestroy()
    }
}
