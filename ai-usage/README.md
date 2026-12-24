# AI Usage Multi (Noctalia plugin)

One bar capsule listing **several** [ai-usagebar](https://github.com/akitaonrails/ai-usagebar)
providers side by side — e.g. Claude, ChatGPT Codex, Grok Build (Cursor), Grok,
Command Code, omp pass (Stencil), Vercel Token Pass, X Subscription, Grok Bot
and OpenCode — with a details panel. Powered by `ai-usagebar usage --json`.

Enable **Vercel Token Pass via OpenCode** in plugin settings to fetch 5-hour
and monthly usage from Vercel AI Gateway. This requires `jq`, `curl` and a
literal `provider.vercel.options.apiKey` in `~/.config/opencode/opencode.json`.

Plugin id: `diasbaskara/ai-usage`

## Install as a Noctalia source

```sh
noctalia msg plugins source add diasbaskara git https://github.com/diasbaskara/noctalia-plugins
noctalia msg plugins enable diasbaskara/ai-usage
```

Then add a widget to the bar (`Settings → Bar`) or in `settings.toml`:

```toml
[plugin_settings."diasbaskara/ai-usage"]
vendors = [
    "anthropic", "cursor", "supergrok", "opencode-go", "grokbot",
    "stencil", "commandcode", "vercel", "x-subscription", "openai", "antigravity",
]

[widget.ai_multi]
type = "diasbaskara/ai-usage:bar"

[bar.default]
start = [ "ai_multi", "clock", "workspaces", "media" ]
```

Reload: `noctalia msg config-reload`.

## Settings

- `refresh_minutes` (plugin): poll interval, default 2.
- `vendors` (plugin): subscriptions shown on the bar, in display order.
  Open the panel and click the gear (**Manage subscriptions**) to add, remove,
  or reorder them in Settings → Plugins. Run `ai-usagebar vendors` for the
  full list. `supergrok` is displayed as SuperGrok (weekly X Subscription
  pool), `cursor` is displayed as Grok Build (Cursor monthly plan), `stencil`
  is Stencil's omp pass, `commandcode` is Command Code, `vercel` is Vercel AI
  Gateway, `x-subscription` is the single-account X Subscription, and `openai`
  is ChatGPT/Codex (`chatgpt` and `codex` are accepted as aliases).
  For Google Antigravity (`agy`), enable `[antigravity]` in ai-usagebar.
  The widget shows quota used, while `agy usage --json` reports quota remaining.
- `show_glyph`, `show_reset` (widget): icons and reset countdowns.

Every provider's detail view has a **Manage subscription** button that opens
its billing/dashboard page.

Which providers appear in the report is controlled by
`~/.config/ai-usagebar/config.toml` (`enabled = true`).

When `ai-usagebar` cannot read Grok Build's unified sign-in for `supergrok`,
the poller falls back to the official Grok CLI's `grok usage --json` and merges
that plan reading into the Grok entry. If `grok usage` returns the legacy
Cursor Pro monthly plan (same reset as `cursor`), the poller rejects it instead
of showing it as weekly SuperGrok usage.

## Layout

The panel is header / content / footer: title and refresh on top, a provider
sidebar beside the selected provider's limit cards, and the global
"use X first" suggestion as a footer card.

Bar chips, the sidebar, and the global suggestion share one priority ranking:
usable providers first, ordered by how little of their soonest-expiring usable
window remains relative to that window's length (hourly/session, weekly, and
monthly limits compete on the same normalized scale, with more headroom as the
tie-breaker). Exhausted providers (any shared session/weekly/monthly cap at
100%) follow by recovery time; errors and providers with no data keep their
configured order last.

- `service.luau` — single poller owning `ai-usagebar usage --json`.
- `bar.luau` — capsule: one chip per configured provider, priority-sorted.
- `panel.luau` — sidebar, limit cards, error cards with login actions.
- `assets/icons/` — brand marks, theme-paired (`x.svg` dark, `x-light.svg` light).
