package com.bfclash.client.service.models

data class NotificationParams(
    val title: String = "BFClash",
    val stopText: String = "STOP",
    val onlyStatisticsProxy: Boolean = false,
    val showStopAction: Boolean = true,
)
