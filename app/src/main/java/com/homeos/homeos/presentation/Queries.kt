package com.homeos.homeos.presentation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.lifecycle.compose.collectAsStateWithLifecycle

/** Collects a live database query; re-runs when any of [tables] changes or [keys] change. */
@Composable
fun <R> HomeViewModel.query(vararg tables: String, keys: Array<Any?> = emptyArray(), initial: R, block: () -> R): State<R> {
    val flow = remember(*keys) { observe(*tables) { block() } }
    return flow.collectAsStateWithLifecycle(initial)
}
