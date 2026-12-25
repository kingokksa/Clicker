package com.clicker.app

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

data class HoldTriggerSpec(
    val keyCode: Int,
    val action: String,
    val intervalMs: Long,
    val x: Float,
    val y: Float,
)

class ClickerAccessibilityService : AccessibilityService() {

    companion object {
        var instance: ClickerAccessibilityService? = null

        // Native-level pause flag — checked before dispatching any gesture.
        // Set by FloatingControlPanel when user interacts with it.
        @Volatile
        var gesturePaused = false

        // Emergency stop flag — prevents all future gestures until cleared
        @Volatile
        var emergencyStopped = false
    }

    private val holdHandler = Handler(Looper.getMainLooper())
    private var holdRunnable: Runnable? = null
    private var holdActiveKey = -1

    @Volatile
    private var holdTriggers: List<HoldTriggerSpec> = emptyList()

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        // Do NOT call setServiceInfo() here — it would override XML config
        // which already declares canPerformGestures="true"
        android.util.Log.d("Clicker", "AccessibilityService connected")
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
    }

    override fun onInterrupt() {
    }

    override fun onDestroy() {
        stopHoldLoop()
        super.onDestroy()
        instance = null
    }

    override fun onKeyEvent(event: KeyEvent): Boolean {
        val trigger = holdTriggers.firstOrNull { it.keyCode == event.keyCode } ?: return false
        when (event.action) {
            KeyEvent.ACTION_DOWN -> {
                if (holdActiveKey != event.keyCode) {
                    holdActiveKey = event.keyCode
                    startHoldLoop(trigger)
                }
                return true
            }
            KeyEvent.ACTION_UP -> {
                if (holdActiveKey == event.keyCode) {
                    holdActiveKey = -1
                    stopHoldLoop()
                }
                return true
            }
        }
        return false
    }

    fun configureHoldTriggers(list: List<HoldTriggerSpec>) {
        holdTriggers = list
        if (list.isEmpty()) {
            holdActiveKey = -1
            stopHoldLoop()
        }
    }

    private fun startHoldLoop(trigger: HoldTriggerSpec) {
        stopHoldLoop()
        val interval = trigger.intervalMs.coerceIn(20L, 600000L)
        val runnable = object : Runnable {
            override fun run() {
                if (holdActiveKey != trigger.keyCode) return
                dispatchHoldTap(trigger)
                holdHandler.postDelayed(this, interval)
            }
        }
        holdRunnable = runnable
        holdHandler.post(runnable)
    }

    private fun stopHoldLoop() {
        holdRunnable?.let { holdHandler.removeCallbacks(it) }
        holdRunnable = null
    }

    private fun dispatchHoldTap(trigger: HoldTriggerSpec) {
        if (emergencyStopped || gesturePaused) return
        try {
            val path = Path()
            path.moveTo(trigger.x, trigger.y)
            val duration = if (trigger.action == "touchLongPress") 400L else 50L
            val stroke = GestureDescription.StrokeDescription(path, 0, duration)
            val gesture = GestureDescription.Builder().addStroke(stroke).build()
            dispatchGesture(gesture, null, null)
        } catch (_: Exception) {
        }
    }

    fun findNodeCenter(query: String): DoubleArray? {
        val root = rootInActiveWindow ?: return null
        return searchNode(root, query, 0)
    }

    private fun searchNode(node: AccessibilityNodeInfo?, query: String, depth: Int): DoubleArray? {
        if (node == null || depth > 40) return null
        val text = node.text?.toString() ?: ""
        val desc = node.contentDescription?.toString() ?: ""
        if ((text.contains(query, ignoreCase = true) || desc.contains(query, ignoreCase = true)) && node.isVisibleToUser) {
            val rect = Rect()
            node.getBoundsInScreen(rect)
            if (rect.width() > 0 && rect.height() > 0) {
                return doubleArrayOf(rect.exactCenterX().toDouble(), rect.exactCenterY().toDouble())
            }
        }
        for (i in 0 until node.childCount) {
            val found = searchNode(node.getChild(i), query, depth + 1)
            if (found != null) return found
        }
        return null
    }
}
