// oxlint-disable-next-line import/no-unassigned-import -- Load the generated NSH module declaration before augmenting its documented asynchronous test contract.
import 'nsh/test'

declare module 'nsh/test' {
  /** NSH 0.5 waits for an asynchronous test body and reports its rejection. */
  export function test(name: string, body: () => Promise<void>, timeout?: number | null): void
}
