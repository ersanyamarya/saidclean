# Providers

A provider is the model that cleans up your words. Choose it in Settings → Provider or in the menu bar panel.

**Apple on-device (default).** No key and no setup beyond Apple Intelligence. Nothing is sent off the Mac.

**Ollama.** Saidclean looks for a server at `http://localhost:11434` and lists its models. No key. Start it with
`ollama serve` and get a model with `ollama pull llama3.2`. You can change the address if Ollama runs on another machine;
your words are then sent there.

**OpenAI-compatible.** Works with OpenAI, LM Studio, OpenRouter, vLLM and similar servers.

- Base URL: default `https://api.openai.com/v1`. A base URL with or without `/v1` is accepted.
- Model: type the model name, or press Find Models to list the server's `/v1/models`.
- API key: optional. Local servers need none.

**Anthropic.**

- Base URL: default `https://api.anthropic.com`.
- Model: default `claude-haiku-5-5`.
- API key: required.

Use Test Connection to run a short sentence through the selected provider. It reports the time taken or the error (bad key,
unknown model, unreachable, timed out).

**Cloud providers receive your transcript.** With OpenAI-compatible or Anthropic selected, the raw transcript and the
cleanup prompt are sent to the base URL you set. Choose the on-device provider if the text must stay on the Mac.

Other provider rules:

- The timeout is 5 seconds by default and can be set from 2 to 15 seconds. After the timeout, the raw transcript is pasted.
- API keys are sent only over HTTPS, or to a server on this Mac (`localhost`, `127.0.0.0/8`, `::1`). A key is tied to the
  scheme, host and port it was saved for.
- Redirects are not followed.
- The app allows plain HTTP to local servers only (`NSAllowsLocalNetworking`), not in general.
