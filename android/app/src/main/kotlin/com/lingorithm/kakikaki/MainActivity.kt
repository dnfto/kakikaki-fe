package com.lingorithm.kakikaki

import android.os.Build
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch

class MainActivity : FlutterActivity() {
    private val localAiScope = MainScope()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.lingorithm.kakikaki/local-diary-ai",
        ).setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                if (call.method == "availability") result.success("unavailable")
                else result.error("local_ai_unavailable", null, null)
                return@setMethodCallHandler
            }

            localAiScope.launch {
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
                        "correct" -> {
                            val prompt = call.argument<String>("prompt")
                            if (prompt == null || model.checkStatus() != FeatureStatus.AVAILABLE) {
                                result.error("local_ai_unavailable", null, null)
                            } else {
                                val response = model.generateContent(prompt)
                                val text = response.candidates.firstOrNull()?.text
                                if (text.isNullOrBlank()) {
                                    result.error("local_correction_failed", null, null)
                                } else {
                                    result.success(text)
                                }
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    result.error("local_ai_failed", null, null)
                }
            }
        }
    }

    override fun onDestroy() {
        localAiScope.cancel()
        super.onDestroy()
    }
}
