package com.clicker.app

import android.accessibilityservice.AccessibilityService
import android.graphics.Rect
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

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
        super.onDestroy()
        instance = null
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
