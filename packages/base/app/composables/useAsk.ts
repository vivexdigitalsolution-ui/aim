// Our own pop-up boxes, in the app's look, instead of the browser's "hub.paw-j.com says" ones. <AskDialog /> in app.vue draws them.
export interface AskOptions { title?: string; ok?: string; cancel?: string; danger?: boolean; alt?: string; value?: string }      // alt: a second action, see askChoice
export interface AskBox extends AskOptions { message: string; input?: { label: string }; done: (answer: string | null) => void }

const box = shallowRef<AskBox | null>(null)
export const useAskBox = () => box

function open(message: string, options: AskOptions, input?: { label: string }) {
  box.value?.done(null)                          // one at a time: an older question counts as cancelled
  return new Promise<string | null>((resolve) => {
    const mine: AskBox = { message, ...options, input, done: (answer) => { if (box.value === mine) box.value = null; resolve(answer) } }
    box.value = mine
  })
}

/** A yes or no question. True only when the person presses the action button. */
export const askYes = async (message: string, options: AskOptions = {}) => (await open(message, options)) !== null

/** Two actions and Cancel: 'ok' is the main one, 'alt' the other. Null when cancelled. */
export const askChoice = async (message: string, options: AskOptions & { alt: string }) => (await open(message, options)) as 'ok' | 'alt' | null

/** A question that needs a written answer. Null when cancelled; otherwise the text, never empty. */
export const askText = (message: string, options: AskOptions & { label?: string } = {}) => open(message, options, { label: options.label || 'Reason' })
