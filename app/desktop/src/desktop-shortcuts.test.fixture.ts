import { MutableHashMap, Option } from 'effect'

import type { ShortcutBoundary } from './desktop-shortcuts.ts'

export interface ShortcutFixture {
  boundary: ShortcutBoundary
  events: Readonly<string[]>
  press: () => void
}

export const shortcutFixture = (access = Promise.resolve(true)): ShortcutFixture => {
  const callbacks = MutableHashMap.empty<string, () => void>()
  const events: string[] = []
  return {
    boundary: {
      register: async (key, onPress) => {
        if (!(await access)) {
          return false
        }
        events.push(`register:${key}`)
        MutableHashMap.set(callbacks, key, onPress)
        return true
      },
      unregister: (key) => {
        events.push(`unregister:${key}`)
        MutableHashMap.remove(callbacks, key)
      },
    },
    events,
    press: () => {
      Option.getOrThrow(MutableHashMap.get(callbacks, 'cmd+ctrl+j'))()
    },
  }
}
