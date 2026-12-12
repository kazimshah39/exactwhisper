# ExactWhisper design

## Page feedback

Use the shared `SettingsHeading` for Settings pages and detail screens. Put the title on the left and **one message on its right**, in the same header. Leave that slot empty when there’s nothing to say. Wrap longer messages in that slot instead of adding a banner or taking space from the primary action.

| Meaning | Symbol | Accent |
| --- | --- | --- |
| Success | Checkmark in a circle | System green |
| Error | X in an octagon | System red |
| Warning | Exclamation mark in a triangle | System orange |
| Information | Info in a circle | System blue |

Color the symbol, keep the text in the normal foreground color, and use words and a VoiceOver label that make the meaning clear without color. Use system colors that adapt to light, dark, and increased contrast.

- Put the result of a page action here: completion, failure, cancellation, or a useful warning. Keep it on the relevant page. A window-wide message can temporarily occupy the same slot; don’t display both at once.
- Say what happened and, if useful, give one next step. Offer **Dismiss**, or a recovery action such as **Refresh** when appropriate. Don’t repeat the message below the header or by changing an action label (for example, keep **Copy** after copying).
- Keep field validation, model readiness, and ongoing progress beside the affected control. Keep consent and destructive confirmations with the action they approve. The live dictation indicator is separate from Settings; successful or cancelled live dictation stays quiet.

See Apple’s guidance on [color](https://developer.apple.com/design/human-interface-guidelines/color) and [feedback](https://developer.apple.com/design/human-interface-guidelines/feedback).
