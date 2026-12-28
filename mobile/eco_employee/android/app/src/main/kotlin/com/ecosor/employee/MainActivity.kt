package com.ecosor.employee

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.telecom.PhoneAccountHandle
import android.telecom.TelecomManager
import android.telephony.PhoneStateListener
import android.telephony.TelephonyCallback
import android.telephony.TelephonyManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val DIALER_CHANNEL = "com.ecosor.employee/dialer"
        private const val DIALER_EVENTS = "com.ecosor.employee/dialer_events"
        private const val REQ_CALL_PERMS = 4102
    }

    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermResult: MethodChannel.Result? = null
    private var telephonyCallback: Any? = null
    @Suppress("DEPRECATION")
    private var legacyListener: PhoneStateListener? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DIALER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasCallPermissions" -> {
                    result.success(
                        mapOf(
                            "callPhone" to hasPerm(Manifest.permission.CALL_PHONE),
                            "readPhoneState" to hasPerm(Manifest.permission.READ_PHONE_STATE),
                        ),
                    )
                }
                "requestCallPermissions" -> {
                    val needed = listOf(Manifest.permission.CALL_PHONE, Manifest.permission.READ_PHONE_STATE)
                        .filter { !hasPerm(it) }
                    if (needed.isEmpty()) {
                        result.success(true)
                    } else {
                        pendingPermResult = result
                        ActivityCompat.requestPermissions(this, needed.toTypedArray(), REQ_CALL_PERMS)
                    }
                }
                "getSimAccounts" -> {
                    result.success(listSimAccounts())
                }
                "launchCall" -> {
                    val rawPhone = call.argument<String>("phone") ?: ""
                    val simAccountId = call.argument<String>("simAccountId")
                    launchSafeCall(rawPhone, simAccountId, result)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, DIALER_EVENTS).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    startObservingCallState()
                }

                override fun onCancel(arguments: Any?) {
                    stopObservingCallState()
                    eventSink = null
                }
            },
        )
    }

    private fun hasPerm(perm: String): Boolean =
        ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CALL_PERMS) {
            val granted = hasPerm(Manifest.permission.CALL_PHONE)
            pendingPermResult?.success(granted)
            pendingPermResult = null
            if (eventSink != null && hasPerm(Manifest.permission.READ_PHONE_STATE)) {
                startObservingCallState()
            }
        }
    }

    private fun listSimAccounts(): List<Map<String, String>> {
        if (!hasPerm(Manifest.permission.READ_PHONE_STATE)) return emptyList()
        val tm = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager ?: return emptyList()
        return try {
            tm.callCapablePhoneAccounts.mapIndexed { idx, handle ->
                val account = tm.getPhoneAccount(handle)
                val label = account?.label?.toString()?.takeIf { it.isNotBlank() } ?: "SIM ${idx + 1}"
                mapOf("id" to handle.id, "label" to label)
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    /**
     * SRS §19: Block MMI/USSD (*, #) and short/emergency numbers.
     * Uses TelecomManager.placeCall when CALL_PHONE is granted; falls back to ACTION_DIAL.
     */
    private fun launchSafeCall(rawPhone: String, simAccountId: String?, result: MethodChannel.Result) {
        val cleaned = rawPhone.trim()
        if (cleaned.contains("*") || cleaned.contains("#")) {
            result.error("MMI_BLOCKED", "MMI/USSD codes are not permitted", null)
            return
        }
        val digits = cleaned.replace(Regex("[^0-9]"), "")
        if (digits.length < 10) {
            result.error("INVALID_NUMBER", "Short or emergency numbers are not permitted", null)
            return
        }

        val uri = Uri.fromParts("tel", cleaned, null)
        try {
            if (hasPerm(Manifest.permission.CALL_PHONE)) {
                val tm = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                if (tm != null) {
                    val extras = Bundle()
                    if (!simAccountId.isNullOrBlank()) {
                        val handle: PhoneAccountHandle? = tm.callCapablePhoneAccounts.firstOrNull { it.id == simAccountId }
                        if (handle == null) {
                            result.error("SIM_UNAVAILABLE", "Selected work SIM is no longer available", null)
                            return
                        }
                        extras.putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handle)
                    }
                    tm.placeCall(uri, extras)
                    result.success(mapOf("mode" to "telecom_place_call"))
                    return
                }
            }
            val intent = Intent(Intent.ACTION_DIAL, uri)
            startActivity(intent)
            result.success(mapOf("mode" to "action_dial_fallback"))
        } catch (e: Exception) {
            result.error("LAUNCH_FAILED", e.message ?: "Failed to launch dialer", null)
        }
    }

    private fun emitState(state: Int) {
        val label = when (state) {
            TelephonyManager.CALL_STATE_RINGING -> "RINGING"
            TelephonyManager.CALL_STATE_OFFHOOK -> "OFFHOOK"
            TelephonyManager.CALL_STATE_IDLE -> "IDLE"
            else -> "UNKNOWN"
        }
        runOnUiThread {
            eventSink?.success(mapOf("state" to label, "timestampMs" to System.currentTimeMillis()))
        }
    }

    private fun startObservingCallState() {
        if (!hasPerm(Manifest.permission.READ_PHONE_STATE)) return
        val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager ?: return
        stopObservingCallState()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val cb = object : TelephonyCallback(), TelephonyCallback.CallStateListener {
                override fun onCallStateChanged(state: Int) = emitState(state)
            }
            telephonyCallback = cb
            tm.registerTelephonyCallback(mainExecutor, cb)
        } else {
            @Suppress("DEPRECATION")
            val listener = object : PhoneStateListener() {
                @Deprecated("Deprecated in Java")
                override fun onCallStateChanged(state: Int, phoneNumber: String?) = emitState(state)
            }
            legacyListener = listener
            @Suppress("DEPRECATION")
            tm.listen(listener, PhoneStateListener.LISTEN_CALL_STATE)
        }
    }

    private fun stopObservingCallState() {
        val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (telephonyCallback as? TelephonyCallback)?.let { tm.unregisterTelephonyCallback(it) }
            telephonyCallback = null
        } else {
            @Suppress("DEPRECATION")
            legacyListener?.let { tm.listen(it, PhoneStateListener.LISTEN_NONE) }
            legacyListener = null
        }
    }
}
