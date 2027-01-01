package com.jh.proj.coroutineviz.session.source.debugprobes

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.DisposableHandle
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.debug.CoroutineInfo
import kotlinx.coroutines.debug.State
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.coroutines.CoroutineContext

/**
 * Terminal outcome of an observed coroutine's [Job], recorded by the adapter's
 * `invokeOnCompletion` handler (GAP-EXCEPTIONS-BLIND). The DebugProbes DUMP
 * cannot distinguish completed/cancelled/failed (v1 tradeoff A3), but the Job
 * completion cause can: `null` cause = normal completion (no outcome recorded),
 * [CancellationException] = cancelled, any other Throwable = failed.
 */
data class CompletionOutcome(
    val cancelled: Boolean,
    val exceptionType: String?,
    val message: String?,
)

/**
 * The ONLY production component that touches `kotlinx.coroutines.debug` types.
 * Maps a real [CoroutineInfo] (or a fakeable [RawInfo] proxy) to the pure
 * [CoroutineSnapshot] the diff/synthesize layers consume.
 *
 * Identity (Research Pitfall 1 / threat T-06-05): keyed on the coroutine's [Job]
 * reference identity ([System.identityHashCode]) while alive. When `job` is null,
 * a synthetic stable key is derived from the creation-stack signature plus a
 * first-seen ordinal — the same identity re-resolves to the same key on re-dump,
 * so a stable coroutine set never double-emits.
 *
 * `CoroutineInfo`'s public constructor takes the `internal` `DebugCoroutineInfo`,
 * so it cannot be hand-built in tests; the adapter is therefore factored around
 * [RawInfo] so field extraction is unit-tested without real DebugProbes
 * ([CoroutineInfoAdapterTest]). The real [toSnapshot] overload only forwards.
 *
 * An adapter instance is stateful (it remembers job→key and synthetic ordinals)
 * and must live for the lifetime of one [DebugProbesSource] poll loop.
 */
class CoroutineInfoAdapter {
    /**
     * Fakeable proxy of the fields the adapter reads off a real [CoroutineInfo].
     * `job` is nullable to exercise the synthetic-key fallback in tests.
     */
    data class RawInfo(
        val state: CoroState,
        val job: Job?,
        val context: CoroutineContext,
        val creationStackTrace: List<StackTraceElement>,
        val lastObservedStackTrace: List<StackTraceElement>,
        /**
         * The thread last observed running this coroutine (15-08 Task 2, from
         * `CoroutineInfo.lastObservedThread`). Defaulted null so hand-built
         * fixtures stay source-compatible; null = DebugProbes had no thread.
         */
        val lastObservedThread: Thread? = null,
    )

    // job identity-hash -> assigned key token (stable while the Job is referenced).
    private val jobKeys = ConcurrentHashMap<Int, String>()

    // creation-stack signature -> synthetic key token, for null-job coroutines.
    private val syntheticKeys = ConcurrentHashMap<String, String>()
    private val syntheticOrdinal = AtomicInteger(0)

    // key token -> recorded terminal outcome; consumed (removed) at Vanished time
    // (GAP-EXCEPTIONS-BLIND). Entries are keyed by observed coroutines and consumed
    // when they vanish — same lifetime envelope as jobKeys.
    private val outcomes = ConcurrentHashMap<String, CompletionOutcome>()

    // job identity-hash -> invokeOnCompletion handle. Registration guard: each Job
    // gets EXACTLY ONE handler no matter how many polls observe it (T-15-08-03);
    // all handles are disposed on reset().
    private val completionHandles = ConcurrentHashMap<Int, DisposableHandle>()

    /**
     * Drop all accumulated identity state (job→key and synthetic signature→key).
     *
     * The adapter's identity maps are scoped to ONE poll-loop run. A
     * [DebugProbesSource] restart (`stop()` then `start()`) resets its `prev`
     * snapshot to empty, so without also resetting the adapter a coroutine whose
     * synthetic key was cached in the prior run would re-resolve to the same key
     * against an empty `prev` and be re-`Appeared` (re-emitting its full
     * CREATED/STARTED lifecycle) even though it already completed (WR-03). The
     * source calls this on every `start()` so synthetic identity is run-scoped.
     */
    fun reset() {
        jobKeys.clear()
        syntheticKeys.clear()
        syntheticOrdinal.set(0)
        // Run-scoped completion tracking (WR-03 precedent): dispose every
        // registered invokeOnCompletion handle and drop recorded outcomes so a
        // restart neither leaks handlers nor reports a prior run's failures.
        completionHandles.values.forEach { it.dispose() }
        completionHandles.clear()
        outcomes.clear()
    }

    /**
     * Consume-once read of a coroutine's recorded terminal outcome: REMOVES and
     * returns the entry, or null when the coroutine completed normally (or was
     * never observed with a Job). Called by [DebugProbesSource] at Vanished time.
     */
    fun completionOutcome(key: CoroKey): CompletionOutcome? = outcomes.remove(key.token)

    /**
     * Register the one-per-Job completion handler (guarded by [completionHandles]).
     * `invokeOnCompletion` on an already-completed Job fires synchronously, so an
     * outcome is always recorded before the coroutine's Vanished delta is diffed.
     */
    private fun registerCompletionHandler(
        identity: Int,
        token: String,
        job: Job,
    ) {
        completionHandles.computeIfAbsent(identity) {
            job.invokeOnCompletion { cause ->
                when {
                    cause == null -> Unit // normal completion: no entry.
                    cause is CancellationException ->
                        outcomes[token] = CompletionOutcome(cancelled = true, exceptionType = null, message = cause.message)
                    else ->
                        outcomes[token] =
                            CompletionOutcome(
                                cancelled = false,
                                exceptionType = cause::class.java.name,
                                message = cause.message,
                            )
                }
            }
        }
    }

    private fun stackSignature(stack: List<StackTraceElement>): String =
        stack.joinToString("|") { "${it.className}#${it.methodName}:${it.lineNumber}" }

    private fun keyFor(
        job: Job?,
        creationStackTrace: List<StackTraceElement>,
        lastObservedStackTrace: List<StackTraceElement>,
    ): CoroKey {
        if (job != null) {
            val identity = System.identityHashCode(job)
            val token = jobKeys.computeIfAbsent(identity) { "job:$identity" }
            registerCompletionHandler(identity, token, job)
            return CoroKey(token)
        }
        // Synthetic fallback: stable across re-dumps for the same identity, scoped
        // to one run (the source resets the adapter on each start, WR-03).
        //
        // The synthetic identity combines the creation signature with the
        // last-observed (suspension) signature so two CONCURRENT coroutines that
        // share a creation site but are parked at different points do not collapse
        // onto a single key (WR-03). The `#ordinal` keeps keys distinct even when
        // both signatures collide. Residual v1 limitation: two concurrent
        // null-job coroutines created AND parked at the identical point are
        // genuinely indistinguishable from DebugProbes alone and may still merge.
        val signature = stackSignature(creationStackTrace) + "@@" + stackSignature(lastObservedStackTrace)
        val token =
            syntheticKeys.computeIfAbsent(signature) { "synthetic:#${syntheticOrdinal.getAndIncrement()}" }
        return CoroKey(token)
    }

    /** Map a fakeable [RawInfo] (the unit-tested path) to a [CoroutineSnapshot]. */
    fun toSnapshot(raw: RawInfo): CoroutineSnapshot {
        val location = SourceAttribution.fromCreationStack(raw.creationStackTrace)

        // Thread#getId(): threadId() is JDK 19+; core pins JVM 17 (15-08 Task 2).
        @Suppress("DEPRECATION")
        val observedThreadId = raw.lastObservedThread?.id
        return CoroutineSnapshot(
            key = keyFor(raw.job, raw.creationStackTrace, raw.lastObservedStackTrace),
            state = raw.state,
            label = SourceAttribution.label(raw.context),
            dispatcherName = SourceAttribution.dispatcherName(raw.context),
            function = location.function,
            fileName = location.fileName,
            lineNumber = location.lineNumber,
            reason = SourceAttribution.reason(raw.lastObservedStackTrace),
            lastObservedStackTrace = raw.lastObservedStackTrace,
            threadId = observedThreadId,
            threadName = raw.lastObservedThread?.name,
        ).also { it.origin = SourceAttribution.origin(raw.creationStackTrace) }
    }

    /**
     * Map a real [CoroutineInfo] by forwarding into the unit-tested [RawInfo] core.
     *
     * NOTE (15-08 Task 2): the PUBLIC [CoroutineInfo] wrapper DROPS the observed
     * thread (its fields are context/state/stacks only), so this path leaves
     * `lastObservedThread` null. The thread-aware production path is
     * [DebugProbesImplBridge.dumpRawInfos] into the [RawInfo]-based [toSnapshots].
     */
    @OptIn(ExperimentalCoroutinesApi::class)
    fun toSnapshot(info: CoroutineInfo): CoroutineSnapshot =
        toSnapshot(
            RawInfo(
                state = info.state.toCoroState(),
                job = info.job,
                context = info.context,
                creationStackTrace = info.creationStackTrace,
                lastObservedStackTrace = info.lastObservedStackTrace(),
            ),
        )

    /**
     * Batch map a whole DebugProbes dump in ONE pass, reconstructing the
     * parent/child hierarchy (Phase 8, D-01/D-02). Each returned snapshot carries
     * `parentKey` = the [CoroKey] of its nearest OBSERVED ancestor (or null for a
     * tree root / the synthetic null-job path).
     *
     * Key consistency is the whole point (threat T-08-02): the parent reference is
     * resolved through the SAME [keyFor]/`jobKeys` cache as the child's own [key], so
     * a parent Job yields the identical token the parent coroutine receives — edges
     * connect with ZERO downstream change. We first materialise every observed
     * snapshot (which populates `jobKeys` for every observed Job), then resolve each
     * parent Job's already-cached key.
     */
    @OptIn(ExperimentalCoroutinesApi::class)
    fun toSnapshots(infos: List<CoroutineInfo>): List<CoroutineSnapshot> =
        toSnapshots(
            infos.map {
                RawInfo(
                    state = it.state.toCoroState(),
                    job = it.job,
                    context = it.context,
                    creationStackTrace = it.creationStackTrace,
                    lastObservedStackTrace = it.lastObservedStackTrace(),
                )
            },
        )

    /**
     * Fakeable [RawInfo]-based batch core (unit-tested without real DebugProbes).
     * Mirrors the single-info [toSnapshot]/[toSnapshots] forwarding split.
     */
    @JvmName("toSnapshotsRaw")
    fun toSnapshots(raws: List<RawInfo>): List<CoroutineSnapshot> {
        // First pass: produce each snapshot via the existing field-extraction path.
        // This also issues every observed Job's CoroKey into the jobKeys cache.
        val snapshots = raws.map { raw -> raw to toSnapshot(raw) }

        // Build the nearest-observed-ancestor map over the observed Job set.
        val observedJobs = raws.mapNotNull { it.job }.toHashSet()
        val reconstructor = HierarchyReconstructor.build(observedJobs)

        // Second pass: link parentKey by resolving the parent Job through the SAME
        // jobKeys cache (already populated above), so child.parentKey == parent.key.
        return snapshots.map { (raw, snap) ->
            val job = raw.job ?: return@map snap // null-job: no reliable parent.
            val parentJob = reconstructor.nearestObservedParent(job) ?: return@map snap
            snap.copy(parentKey = keyFor(parentJob, emptyList(), emptyList())).also { it.origin = snap.origin }
        }
    }

    private fun State.toCoroState(): CoroState =
        when (this) {
            State.CREATED -> CoroState.CREATED
            State.RUNNING -> CoroState.RUNNING
            State.SUSPENDED -> CoroState.SUSPENDED
        }
}
