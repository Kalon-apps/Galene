// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension ConfigScriptController {
    func installTimers(_ timers: [ConfigScriptTimer]) -> Task<Void, Never>? {
        guard let queue = callbackQueue, let controller = wmController else { return nil }
        let setup = Task { [
            generation = queue.generation,
            timerSleep,
            timerNow,
            weak self,
            weak queue,
            weak controller
        ] in
            await generation.startTimers(
                timers,
                sleep: timerSleep,
                now: timerNow,
                capture: { [weak self, weak queue, weak controller] reads in
                    guard !Task.isCancelled, let self, let queue, let controller,
                          callbackQueue === queue else { return nil }
                    return queue.capture(reads: reads, controller: controller)
                },
                deliver: { [weak self, weak queue, weak controller] result, target in
                    guard !Task.isCancelled, let self, let queue, let controller,
                          callbackQueue === queue else { return }
                    await queue.applyTimer(result, target: target, controller: controller, owner: self)
                }
            )
        }
        if !timers.isEmpty {
            timerWorker = Task { [generation = queue.generation] in
                await setup.value
                await generation.waitForTimers()
            }
        }
        return setup
    }

    func installEvents(_ events: [ConfigScriptEventListener]) {
        guard !events.isEmpty, let controller = wmController, let queue = callbackQueue else { return }
        var kinds = Set(events.map(\.kind))
        let reloaded = kinds.remove(.configReloaded) != nil
        if !kinds.isEmpty {
            eventObservers = ConfigScriptEventObservers(controller: controller, kinds: kinds, queue: queue)
        }
        guard reloaded else { return }
        #if OMNIWM_CONFIG_CALLBACK_TRACE
            ConfigScriptLatencyTrace.eventPayloadBuilt()
        #endif
        ConfigScriptCallbackQueue.publish(.configReloaded, .init(), in: &callbackQueue, controller: controller)
    }

    func acceptedQueue(generation: UInt64) -> ConfigScriptCallbackQueue? {
        guard let callbackQueue, callbackQueue.ruleApplyGeneration == generation else { return nil }
        return callbackQueue
    }
}
