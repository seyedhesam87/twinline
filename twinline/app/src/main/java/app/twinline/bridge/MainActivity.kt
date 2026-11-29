package app.twinline.bridge

import android.Manifest
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Image
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.Row
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle

private val REQUIRED_PERMISSIONS = arrayOf(
    Manifest.permission.BLUETOOTH_CONNECT,
    Manifest.permission.BLUETOOTH_ADVERTISE,
    Manifest.permission.RECEIVE_SMS,
    Manifest.permission.READ_SMS,
    Manifest.permission.SEND_SMS,
    Manifest.permission.READ_CONTACTS,
    Manifest.permission.READ_PHONE_STATE,
    Manifest.permission.READ_CALL_LOG,
    Manifest.permission.CALL_PHONE,
    Manifest.permission.ANSWER_PHONE_CALLS,
    Manifest.permission.POST_NOTIFICATIONS,
)

private fun hasAllPermissions(context: Context) = REQUIRED_PERMISSIONS.all {
    ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
}

private fun bluetoothOn(context: Context) =
    context.getSystemService(BluetoothManager::class.java)?.adapter?.isEnabled == true

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The pairing QR contains the secret: keep it out of screenshots and the recents screen.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        enableEdgeToEdge()
        setContent {
            TwinLineTheme {
                Scaffold(modifier = Modifier.fillMaxSize()) { inner ->
                    Column(
                        modifier = Modifier
                            .padding(inner)
                            .padding(24.dp)
                            .verticalScroll(rememberScrollState())
                            .animateContentSize(),
                        verticalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        App()
                    }
                }
            }
        }
    }
}

@Composable
private fun App() {
    val context = LocalContext.current
    val store = remember { PairingStore(context) }
    var granted by remember { mutableStateOf(hasAllPermissions(context)) }
    var paired by remember { mutableStateOf(store.isPaired()) }

    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        granted = hasAllPermissions(context)
    }
    LifecycleResumeEffect(Unit) {
        granted = hasAllPermissions(context)
        onPauseOrDispose { }
    }

    when {
        !granted -> PermissionScreen(onGrant = { launcher.launch(REQUIRED_PERMISSIONS) })
        !paired -> PairScreen(onCreate = {
            store.createPairing()
            paired = true
        })
        else -> StatusScreen(store = store, onUnpair = {
            context.stopService(Intent(context, BridgeService::class.java))
            store.clear()
            BridgeState.reset()
            paired = false
        })
    }
}

@Composable
private fun PermissionScreen(onGrant: () -> Unit) {
    Text(stringResource(R.string.perm_title), style = MaterialTheme.typography.headlineMedium)
    Text(stringResource(R.string.perm_body), style = MaterialTheme.typography.bodyLarge)
    Button(onClick = onGrant, modifier = Modifier.fillMaxWidth()) {
        Text(stringResource(R.string.perm_grant))
    }
}

@Composable
private fun PairScreen(onCreate: () -> Unit) {
    Text(stringResource(R.string.pair_title), style = MaterialTheme.typography.headlineMedium)
    Text(stringResource(R.string.pair_body), style = MaterialTheme.typography.bodyLarge)
    Button(onClick = onCreate, modifier = Modifier.fillMaxWidth()) {
        Text(stringResource(R.string.pair_create))
    }
}

@Composable
private fun StatusScreen(store: PairingStore, onUnpair: () -> Unit) {
    val context = LocalContext.current
    val connected by BridgeState.connected.collectAsStateWithLifecycle()
    val peer by BridgeState.peerName.collectAsStateWithLifecycle()
    var btOn by remember { mutableStateOf(bluetoothOn(context)) }

    LifecycleResumeEffect(Unit) {
        btOn = bluetoothOn(context)
        onPauseOrDispose { }
    }
    LaunchedEffect(btOn) {
        if (btOn) {
            ContextCompat.startForegroundService(context, Intent(context, BridgeService::class.java))
        }
    }

    val confirmed = remember(connected) { store.isConfirmed() }

    val statusText = when {
        connected && peer != null -> stringResource(R.string.status_connected, peer.orEmpty())
        connected -> stringResource(R.string.status_connected_unknown)
        else -> stringResource(R.string.status_waiting)
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        LinkDot(connected)
        AnimatedContent(
            targetState = statusText,
            transitionSpec = {
                (slideInVertically(tween(350)) { it / 2 } + fadeIn(tween(350))) togetherWith
                    (slideOutVertically(tween(250)) { -it / 2 } + fadeOut(tween(200)))
            },
            label = "status",
        ) { text ->
            Text(text = text, style = MaterialTheme.typography.headlineMedium)
        }
    }

    AnimatedVisibility(
        visible = !btOn,
        enter = expandVertically() + fadeIn(),
        exit = shrinkVertically() + fadeOut(),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(stringResource(R.string.status_bt_off), color = MaterialTheme.colorScheme.error)
            OutlinedButton(
                onClick = { context.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) },
                modifier = Modifier.fillMaxWidth(),
            ) { Text(stringResource(R.string.open_bt_settings)) }
        }
    }

    if (!confirmed) {
        val payload = remember { store.qrPayload() }
        if (payload != null) {
            val qr = remember(payload) { qrBitmap(payload) }
            Text(stringResource(R.string.qr_hint), style = MaterialTheme.typography.bodyLarge)
            Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                Image(
                    bitmap = qr,
                    contentDescription = null,
                    modifier = Modifier
                        .size(280.dp)
                        .background(Color.White)
                        .padding(8.dp),
                )
            }
        }
    } else {
        Text(stringResource(R.string.battery_hint), style = MaterialTheme.typography.bodyMedium)
        OutlinedButton(
            onClick = { context.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) },
            modifier = Modifier.fillMaxWidth(),
        ) { Text(stringResource(R.string.open_battery_settings)) }
    }

    if (confirmed) AudioCard()

    TextButton(onClick = onUnpair, modifier = Modifier.fillMaxWidth()) {
        Text(stringResource(R.string.unpair), color = MaterialTheme.colorScheme.error)
    }
}

/** A small dot that breathes while the link is up and stays dim while it is down. */
@Composable
private fun LinkDot(connected: Boolean) {
    val transition = rememberInfiniteTransition(label = "dot")
    val pulse by transition.animateFloat(
        initialValue = 0.85f,
        targetValue = 1.2f,
        animationSpec = infiniteRepeatable(tween(900), RepeatMode.Reverse),
        label = "pulse",
    )
    val color = if (connected) Color(0xFF2EB67D) else Color(0xFF9E9E9E)
    Box(
        modifier = Modifier
            .size(14.dp)
            .scale(if (connected) pulse else 1f)
            .alpha(if (connected) 1f else 0.6f)
            .clip(CircleShape)
            .background(color),
    )
}

@Composable
private fun AudioCard() {
    val context = LocalContext.current
    LaunchedEffect(Unit) { AdbSetup.init(context) }
    val state by AdbSetup.state.collectAsStateWithLifecycle()
    val info by BridgeState.audioInfo.collectAsStateWithLifecycle()
    Column(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.animateContentSize()) {
        Text(stringResource(R.string.audio_title), style = MaterialTheme.typography.titleMedium)
        val line = when (val s = state) {
            AdbSetup.State.NotSetUp -> stringResource(R.string.audio_steps)
            AdbSetup.State.Searching -> stringResource(R.string.audio_searching)
            AdbSetup.State.WaitingForCode -> stringResource(R.string.audio_waiting_code)
            AdbSetup.State.Pairing -> stringResource(R.string.audio_pairing)
            AdbSetup.State.Ready -> stringResource(R.string.audio_ready)
            is AdbSetup.State.Failed -> stringResource(R.string.audio_failed, s.text) + "\n\n" + stringResource(R.string.audio_steps)
        }
        Text(line, style = MaterialTheme.typography.bodyMedium)
        val ready = state == AdbSetup.State.Ready
        val busy = state == AdbSetup.State.Searching || state == AdbSetup.State.WaitingForCode || state == AdbSetup.State.Pairing
        if (!busy) {
            Button(
                onClick = {
                    AdbSetup.beginPairing()
                    context.startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
                },
                modifier = Modifier.fillMaxWidth(),
            ) { Text(stringResource(if (ready) R.string.audio_setup_again else R.string.audio_setup)) }
        }
        if (info.isNotEmpty()) {
            Text(
                stringResource(R.string.audio_last, info),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
