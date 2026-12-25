# `consent_prompt`: a secret asked in the deployment's trusted dialog

A backend that needs a password or another secret from the person asks the deployment's shell for it through this
interface contract, and receives it in a marked (`_sensitive`) response. The backend never draws the prompt, and the
secret never passes through an app's screens. In Logos Basecamp the shell provides it.

Specs at logos-lips `6cac8335`; `l.N` is a line of the named spec there. Labels: `[SPEC X l.N]` mandated by a spec,
`[Gn]` a recorded decision (logos-core-nim `docs/DECISIONS.md`), `[IMPL]` our default.

## 1. The contract

- **Document:** `contracts/consent_prompt.cddl`, `_interface = "consent_prompt"` [G1171].
- **Root:** `contracts/generated/consent_prompt.root`, written by `lcn-common` (`nix run .#regen`). It is never
  typed by hand, here or in any consumer: read it from that file, from `lib.contracts.consent_prompt.root` of this
  flake, or let the SDK's generator compute it from the document [G1170].
- **Generated files** (`contracts/generated/`): the binding description `consent_prompt.lcnbd`, the C header
  `consent_prompt_types.h`, and `consent_prompt.schema.cbor`, the `logos.schema_response` value a route to the
  contract is opened with [SPEC INTERFACE l.3902-3904]: `{schema: <the document>, interface_schemas: [],
  supporting_schemas: []}`. The `generated-current` check fails when any of them is stale.
- The root does not depend on the pinned Logos common schema: the document imports nothing from it, so a change of
  the common schema leaves it unchanged.
- **One method, `prompt_secret`.** Its response is marked [SPEC INTERFACE l.211-222], so every rule for marked
  payloads applies to it, its failure arm included.

```cddl
consent_prompt.prompt_secret_request = {
  purpose: "unlock" / "create" / "enter",
  message: tstr .size (1..512),
  ? min_bytes: uint16,
  ? max_bytes: uint16,
}

consent_prompt.prompt_secret_response =
  { secret: bstr .size (1..1024) } /
  { failure: { code: "declined" / "busy" / "invalid-request" / "not-local" / "unavailable",
               ? detail: tstr .size (1..256) } }
```

(Abbreviated; the document is authoritative.)

### 1.1 What each field means [G1171]

- **`purpose`** sets the dialog's own words and how often it asks:
  - `unlock`: an existing password, asked once;
  - `create`: a new password, asked twice; the dialog answers only when both entries match, and asks again itself
    on a mismatch;
  - `enter`: an existing secret that is not a password, such as a recovery phrase or a private key, asked once.
- **`message`** is the caller's own text: what the secret is for. The provider shows it apart from its own words and
  marks it as the caller's (§2.1). The request is not marked, so `message` must hold nothing secret.
- **`min_bytes`, `max_bytes`** bound the secret's length in UTF-8 bytes. Each is 1 to 1024, and `min_bytes` is not
  above `max_bytes` (a schema cannot bound an integer outside the prelude aliases, so this is a rule). The dialog
  holds the entry to them before it answers, so the person is not asked a second time for a length the caller would
  refuse. Absent, they mean 1 and 1024.
- **`secret`** is the text as typed, encoded as UTF-8: no Unicode normalization, no terminator. The same password
  typed on another system or with another input method can arrive as different bytes; a backend that derives a key
  from it normalizes first, in its own code.
- **`failure.code`:**

| Code | Meaning |
|---|---|
| `declined` | The person refused, or the provider is holding back prompts from this caller after refusals (§2.5). |
| `busy` | This caller already has a prompt pending, or the provider's queue is full (§2.5). |
| `invalid-request` | `message` breaks the text rules (§2.2), or `min_bytes`/`max_bytes` are out of range. |
| `not-local` | The caller belongs to another Runtime, or is a system service (§2.6). |
| `unavailable` | No dialog can be shown or none was answered: no person or window, the provider is ending, the prompt was closed without an answer. |

- **`failure.detail`** is a diagnostic in the provider's words. It never holds anything typed.

### 1.2 The lists are closed

An extension of an interface may only add declarations [SPEC INTERFACE l.204]. So no purpose, failure code or field
can be added to this contract; a different list is a different contract with another root. A later method (for
example a yes-or-no confirmation drawn by the shell) can come as an extension, and the provider can keep offering this
exact contract as a view, so callers of this version keep working [SPEC INTERFACE l.201-203].

## 2. Rules for every provider [G1172]

### 2.1 What the dialog shows

- The dialog's own words come from `purpose`. The caller is named from the authenticated invocation context: the
  context's `caller` gives its Runtime and module-instance identifiers [SPEC INTERFACE l.2140-2141], which the
  provider maps to the module, and the module to its app, through what it already reads (Runtime Control, its package
  records). The request carries no title, label or app name, so the caller cannot name itself.
- `message` is shown as plain text, never as markup or rich text, apart from the provider's words and the caller's
  identity, and marked as the caller's. This is the rule BCP l.386 sets for approval presentations: authenticated
  identifiers apart from caller-supplied descriptions.
- A trusted dialog keeps every key typed into it: no other code in the provider's process can take one. With Qt
  (the presentation profile's rules for trusted dialogs, its §7.6): the dialog is a Widgets dialog of the provider's
  own, window-modal (a sheet on macOS) and never in a view's window. Through `logos-qt-host`'s trusted-dialog
  helper it ends a half-typed shortcut when it becomes active and claims every key, leaving only the menu bar's
  question on macOS and its own mnemonics elsewhere, and while it is open the host refuses view-window activation.
  So no `Shortcut` or Controls `Action` of a view sharing the process takes Return, Esc, a letter or a character
  typed with a modifier from it, and the application's menu keys behave as with any such dialog.

### 2.2 Text rules for `message` [IMPL]

The provider answers `invalid-request`, and shows nothing, when `message`:
- holds a C0 or C1 control character other than LF (U+000A), or DEL (U+007F);
- holds a line or paragraph separator (U+2028, U+2029), which toolkits show as line breaks;
- holds a bidirectional embedding, override or isolate control (U+202A-U+202E, U+2066-U+2069), or a direction mark
  (U+200E, U+200F, U+061C);
- has more than 8 lines.

### 2.3 The secret's buffers

- The provider erases every temporary copy of the secret after its last use [SPEC INTERFACE l.361], and a path
  whose participants cannot erase must not be set up [SPEC INTERFACE l.368]. So the dialog needs an input control
  whose buffer the provider can erase. Qt's `QLineEdit` cannot be used as it is: it keeps typed characters in its
  undo history, and its `clear()` records them there again.
- Beyond one control: on Qt 6.10.2 every typed character reaches a control in `QString` copies (the key event's text
  among them) that Qt frees without zeroing. A provider built on such a toolkit erases what it holds and states the
  rest as a known limit, as the current Basecamp port does (2026-12-16); it does not claim more.
- The response is encoded by generated code, which erases its own copies; the provider erases what it holds.
- Nothing of the payload, nor of the failure arm, enters a log, audit record or diagnostic [SPEC INTERFACE l.375].

### 2.4 When a prompt shows

- A prompt is shown at once only when the caller's app is in front. Otherwise the provider signals that the app is
  waiting, and shows the prompt when the person opens that app. So nobody answers for an app they do not see, and a
  new dialog never catches a password meant for another one. [IMPL; today's Basecamp rule S2]
- A caller with no app the person can open gets `unavailable`.

### 2.5 How many [IMPL]

- At most one pending prompt per caller instance; a second call while one is pending gets `busy`.
- One dialog at a time. The provider documents its queue's bound, per caller and in total [SPEC BCP l.383]; beyond
  it, `busy`.
- After refusals, a provider may answer `declined` without showing anything for a while, so a backend that asks
  again after every refusal cannot keep the person in a loop. It documents how long.

### 2.6 Only local callers

- **Remote prompts are refused by the Runtime.** A route over `logos.remote.tls-tcp` or `logos.remote.quic` whose
  permitted methods include `prompt_secret` is refused before a ticket is issued [SPEC RUNTIME l.2939, l.1808], and an
  absent method list includes it [SPEC RUNTIME l.2935].
- As a second line, the provider answers `not-local` to a caller whose Runtime identifier is not its own Runtime's,
  and to a system-service caller, which has no module instance [SPEC INTERFACE l.2142]. Runtime identifiers say
  nothing about machines [SPEC INTERFACE l.2146]: "local" here means "of this Runtime". [IMPL]
- An adapter or facade calls under its own identity [SPEC INTERFACE l.207], so it is the caller shown, and it needs a
  grant of its own.

### 2.7 Cancellation and ending

- When a caller cancels its call [SPEC INTERFACE §2.9], the provider closes that prompt, erases what was typed, and
  still completes the call exactly once, with `unavailable`, then releases it: a provider completes every invocation
  once, including when it observes cancellation [SPEC INTERFACE l.2085]. The Runtime discards that answer.
- Before the provider is destroyed, every pending call must end [SPEC INTERFACE l.2114-2115]. So the provider answers
  each pending prompt `unavailable` when it begins to stop, and handles `request_cancel` without waiting for
  `_MODULE_destroy`; otherwise closing the shell hangs until the stop deadline.

### 2.8 What the provider records

The caller (Runtime, module and instance identifiers), the purpose, the time, and whether a dialog was shown. Never
anything of the response: the whole response is marked, its failure arm included, so neither the secret nor the
outcome's code nor `detail` enters a log, audit record or diagnostic [SPEC INTERFACE l.375].

## 3. Rules for every caller [G1172, G1173]

1. **Declare it.** The module declaration lists
   `requires: [{ contract: <the root>, cardinality: "single" }]` (the manifest's `provider_requirement`). It is
   advisory: Runtime never selects a provider from it [SPEC RUNTIME l.860, l.1247], and it is no startup condition
   [SPEC RUNTIME l.712-713]. A
   deployment's installer reads it to tell the person that the app asks for secrets through the shell, and to write
   the grant (§4).
2. **Generate the bindings** from this repository's files with the caller's own SDK (checked by `./checks`, §6):
   - **Use an asynchronous call with a deadline.** A person answers in minutes, and the synchronous forms take no
     deadline (Nim's `invoke`, Rust's `call_typed`, C++'s `prompt_secret`); Rust's is also refused with `NOT_READY`
     on a confined module's thread, where a confined backend's handlers run.
   - Nim (`logos-sdk-nim` 9226c7a): `lcn-gen calls --out:DIR consent_prompt.cddl` writes `consent_prompt_calls.nim`.
     Call `prepareInvoke(route, request, onDone, user, timeoutMs)`, or in a confined module
     `await invokeAsync(route, request, timeoutMs)`. The call names the marked response, so the kit erases it after
     its callback returns.
   - Rust (`logos-sdk-rust` b9240f1): `logos-sdk-gen render --out DIR consent_prompt.lcnbd` writes the types, each
     erasable. It writes no typed client for an interface contract, so call through the route:
     `route.call_async_sensitive::<PromptSecretRequest, PromptSecretResponse>("prompt_secret", &req, Some(ms),
     false)`, which gives the response wrapped in `Sensitive`, erased on drop.
   - C++ (`logos-sdk-cpp` 226ea98): `logos-cpp-gen render consent_prompt.lcnbd --out:DIR` writes the types and the
     document's root (`::logos::sdk::gen::doc_consent_prompt::document.root`), and `logos-cpp-gen client
     consent_prompt.lcnbd --out:DIR` the `ConsentPromptClient`. Call `prompt_secret_async(req, timeout_ms)` or
     `prepare_prompt_secret(req, timeout_ms, on_done)`; both mark the response. The client has no `route_request()`
     for an interface contract.
   - The build must support marked payloads, or the route is refused [SPEC INTERFACE l.368-369]: for Nim, the `orc`
     or `arc` memory manager (`refc` cannot erase, and Logos Core refuses a marked local route in such a build).
3. **Open the route by the root,** with `consent_prompt.root` (as 32 bytes) and the bytes of
   `consent_prompt.schema.cbor`, embedded at build time: Nim `openRoute(set, root, schema, …)`, Rust
   `RouteSet::open_route(root, &schema, Single, …)`, C++ a `RouteRequest` with `contract_root` and `schema_cbor`.
   Neither is typed by hand. A route exposes only its selected contract [SPEC RUNTIME l.868-870], which has no other
   method; an absent method list also permits the well-known `logos.schema` [SPEC RUNTIME l.2935], which does no
   harm. Give each call a deadline long enough for a person (minutes, not seconds), and cancel it when the secret is
   no longer wanted.
4. **No provider is a normal outcome.** With the shell closed, on a remote node or a headless one, route
   establishment fails [SPEC RUNTIME l.1427-1428]; the app tells the person that this action needs the shell open on
   this device. `requires` does not stop the backend from starting.
5. **Log nothing of the response,** the failure arm included: not `declined`, not `detail` [SPEC INTERFACE l.221,
   l.375]. Erase the secret after its last use; the generated code erases only its own copies.
6. **Put nothing secret in `message`.**

## 4. Rules for a deployment [G1173]

- **Only the trusted provider.** Any module could implement this contract and collect secrets. So a deployment
  grants a caller this route only to the one provider it trusts (Basecamp: the shell, named by module), and makes only
  that provider visible to callers: a `single` request never selects a provider that visibility policy hides
  [SPEC RUNTIME l.1424], so another implementer is never chosen, and a misconfiguration only fails the route.
- **No retained commitment.** Audit or retention policy must not ask to retain `prompt_secret`'s response value
  commitment: Runtime then refuses every call `NOT_AUTHORISED` [SPEC INTERFACE l.377].
- **No command channel gets the route.** An operator's command module (logosd: `lcn_call`, which `logosctl call`
  goes through) is never granted this contract, or a terminal could open a prompt and print the answer. Check
  automatic grants too: logosd's grant for a package instance created at run time covers every contract of the
  package. The rule of §2.4 (no app, so `unavailable`) would stop such a call, but is not the only thing to.
- **Not exported for remote use** (and refused there anyway, §2.6).
- **Method names.** No other contract the provider exposes may have a method named `prompt_secret` [SPEC INTERFACE
  l.319-322]; the `provider-accepts` check shows such a module refused.

## 5. What this does not protect

- **The provider's process.** The secret is in the shell's memory while the dialog is up. Whatever can read that
  memory can read it: in Basecamp on macOS and Windows, every view that shares the shell's process, and on Windows
  every app's backend, which runs unsandboxed as the person (Basecamp's `docs/presentation-profile.md`).
- **Look-alikes.** Any program, an app's own screens included, can draw something that looks like the shell's
  dialog. The dialog names the caller from authenticated data; it cannot stop an imitation drawn elsewhere.
- **The caller.** The backend is the intended recipient; the mark does not protect the secret from it
  [SPEC INTERFACE l.381].

## 6. Checks

- `nix flake check`:
  - `generated-current`: the generated files are what `lcn-common` and `tools/schema_response.py` write now;
  - `schema-response-known-answer`: `tools/schema_response.py` writes, for logos-sdk-common's `lcn.storage_fetch`
    document, the very bytes logos-sdk-common's own code computed for it;
  - `provider-accepts`: a provider naming the computed root is accepted with the mark kept; one whose root no longer
    matches the document, or that reuses `prompt_secret` as a method name, is refused.
- `nix flake check ./checks`: the Nim, Rust and C++ SDKs, each at an exact revision, generate their bindings for the
  contract with the mark carried (§3), and the C++ SDK renders a provider of it with the response marked. They live
  in a flake of their own so that a module using this repository locks only `logos-sdk-common` through it.
