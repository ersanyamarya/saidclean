# Workflows

A workflow is a second prompt that runs after cleanup and rewrites the text before it is pasted:

speak → cleanup → workflow → paste

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/workflows-dark.png">
  <img src="images/workflows-light.png" alt="The Workflows tab with the prompt booster's name, provider and prompt" width="640">
</picture>

## Use a mode

Pick one under **Mode** in the menu bar. It stays on until you set it back to **Off**, and the overlay shows its name while
you dictate.

| Built-in mode | What you get |
|---|---|
| Prompt booster | Your rough request as a clearer prompt for an AI model |
| Email writer | A subject line and a polite email |
| To-do list | One action per line |
| Translate to German | Your words in German |
| Make it shorter | The main points only |

## Edit or add workflows

In **Settings → Workflows**, each workflow has a name, a provider, a model and a prompt.

- Put `{{text}}` where your words go. Without it, they are sent after the prompt.
- Server addresses and API keys come from **Settings → Provider**. Leave **Model** empty to use the model saved there.
- A deleted built-in workflow does not come back by itself.

## When something goes wrong

- If the workflow fails or takes more than 30 seconds, the cleaned text is pasted.
- **Esc** cancels, and nothing is pasted.
- **History** keeps the raw text, the cleaned text and the workflow result.

## Choose the model

Apple's on-device model is too weak for the prompt booster: it can do what you asked instead of improving the request, or
invent details. Choose a larger model for it. Each of the other built-in workflows was tried once on Apple's model and gave
a usable result, which is not a thorough test.

With a cloud provider, your text and the workflow prompt leave your Mac. See [Privacy](privacy.md).
