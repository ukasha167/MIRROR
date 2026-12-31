package dev.mirror.companion.app

import androidx.activity.compose.BackHandler
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import dev.mirror.companion.R
import dev.mirror.companion.scan.CodeReader
import dev.mirror.companion.scan.ScannedCode
import java.util.concurrent.Executors

enum class ScanStep {
    /** The camera looks for the code. */
    LOOKING,
    /** The user has not allowed the camera. */
    NO_CAMERA,
    /** The Mac should come now. */
    WAITING,
    /** It did not. */
    NO_ANSWER,
}

class ScanActions(val found: (ScannedCode) -> Unit, val allowCamera: () -> Unit, val again: () -> Unit, val openSettings: () -> Unit, val close: () -> Unit)

/** Reads the code that Mirror on the Mac shows, to connect a Mac that this phone or that Mac forgot. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun ScanPage(step: ScanStep, actions: ScanActions, camera: @Composable (Modifier) -> Unit = { CameraPicture(actions.found, it) }) = Scaffold { room ->
    BackHandler(onBack = actions.close)
    Box(Modifier.fillMaxSize().padding(room).verticalScroll(rememberScrollState()), Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 480.dp).padding(24.dp, 32.dp), Arrangement.spacedBy(20.dp)) {
            val (title, text) = when (step) {
                ScanStep.LOOKING -> R.string.scan_title to R.string.scan_text
                ScanStep.NO_CAMERA -> R.string.scan_no_camera to R.string.scan_no_camera_text
                ScanStep.WAITING -> R.string.scan_waiting to R.string.scan_waiting_text
                ScanStep.NO_ANSWER -> R.string.scan_no_answer to R.string.scan_no_answer_text
            }
            Column(Modifier.semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(12.dp)) {
                Text(stringResource(title), Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineLargeEmphasized)
                Text(stringResource(text), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            val frame = Modifier.fillMaxWidth().aspectRatio(1f).clip(RoundedCornerShape(44.dp))
            when (step) {
                ScanStep.LOOKING -> camera(frame)
                ScanStep.WAITING -> Surface(frame, color = MaterialTheme.colorScheme.primaryContainer) {
                    Box(contentAlignment = Alignment.Center) { LoadingIndicator(color = MaterialTheme.colorScheme.onPrimaryContainer) }
                }
                ScanStep.NO_CAMERA -> Button(actions.allowCamera, Modifier.fillMaxWidth()) { Text(stringResource(R.string.scan_allow_camera)) }
                ScanStep.NO_ANSWER -> {
                    Button(actions.again, Modifier.fillMaxWidth()) { Text(stringResource(R.string.scan_again)) }
                    OutlinedButton(actions.openSettings, Modifier.fillMaxWidth()) { Text(stringResource(R.string.open_developer_options)) }
                }
            }
            TextButton(actions.close, Modifier.align(Alignment.CenterHorizontally)) { Text(stringResource(R.string.cancel)) }
        }
    }
}

/** What the back camera sees. The camera is on only while this is on the screen. */
@Composable
private fun CameraPicture(found: (ScannedCode) -> Unit, modifier: Modifier) {
    val (context, owner) = LocalContext.current to LocalLifecycleOwner.current
    val view = remember { PreviewView(context).apply { implementationMode = PreviewView.ImplementationMode.COMPATIBLE } }
    DisposableEffect(owner) {
        val (worker, main) = Executors.newSingleThreadExecutor() to ContextCompat.getMainExecutor(context)
        var isOver = false
        var provider: ProcessCameraProvider? = null
        val preview = Preview.Builder().build().apply { surfaceProvider = view.surfaceProvider }
        val analysis = ImageAnalysis.Builder().build()
        analysis.setAnalyzer(worker, CodeReader { text ->
            val code = ScannedCode.read(text) ?: return@CodeReader
            main.execute {
                if (isOver) return@execute
                isOver = true
                found(code)
            }
        })
        val wanted = ProcessCameraProvider.getInstance(context)
        wanted.addListener({
            // A phone without a back camera, or one that another app holds, leaves the frame empty.
            if (!isOver) runCatching { provider = wanted.get().also { it.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis) } }
        }, main)
        onDispose {
            isOver = true
            provider?.unbind(preview, analysis)
            worker.shutdown()
        }
    }
    val label = stringResource(R.string.scan_camera)
    AndroidView({ view }, modifier.semantics { contentDescription = label })
}
