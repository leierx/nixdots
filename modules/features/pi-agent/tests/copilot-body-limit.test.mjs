import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

const agent = "@earendil-works/pi-coding-agent";
const stub = `
	export let calls = 0;
	export async function resizeImage(_, mimeType, { maxBytes }) {
		calls++;
		return { mimeType, data: "B".repeat(maxBytes) };
	}
`;
const hooks = registerHooks({
	resolve(specifier, context, nextResolve) {
		if (specifier === agent) return { url: `data:text/javascript,${encodeURIComponent(stub)}`, shortCircuit: true };
		return nextResolve(specifier, context);
	},
});
const api = await import(agent);
const { default: setup, createFitState, fitCopilotPayload } = await import("../extensions/copilot-body-limit.ts");
hooks.deregister();

function image(size = 1_000_000) {
	return { type: "image_url", image_url: { url: `data:image/png;base64,${"A".repeat(size)}` } };
}

function payload(textBytes, ...messages) {
	return {
		messages: [
			{ role: "system", content: "x".repeat(textBytes) },
			...messages.map((content) => ({ role: "user", content })),
		],
	};
}

test("under budget leaves the request untouched", async () => {
	const result = await fitCopilotPayload(payload(0, [image()]), createFitState());
	assert.equal(result.payload, undefined);
	assert.equal(result.beforeBytes, result.afterBytes);
});

test("drops older images first and compresses the newest", async () => {
	const input = payload(4_000_000, [image()], [image()]);
	const result = await fitCopilotPayload(input, createFitState());
	assert.equal(result.omitted, 1);
	assert.equal(result.shrunk, 1);
	assert.ok(result.afterBytes <= 4_800_000);
	const [, older, newest] = result.payload.messages;
	assert.equal(older.content[0].type, "text");
	assert.equal(newest.content[0].type, "image_url");
	assert.ok(newest.content[0].image_url.url.length < input.messages[2].content[0].image_url.url.length);
});

test("two resize passes count the same image once", async () => {
	const calls = api.calls;
	const result = await fitCopilotPayload(payload(4_500_000, [image()]), createFitState());
	assert.equal(api.calls - calls, 2);
	assert.equal(result.shrunk, 1);
	assert.equal(result.omitted, 0);
	assert.ok(result.afterBytes <= 4_800_000);
});

test("an impossible text budget does not discard the newest image", async () => {
	const state = createFitState();
	const result = await fitCopilotPayload(payload(5_100_000, [image()]), state);
	assert.equal(result.omitted, 0);
	assert.equal(state.omittedKeys.size, 0);
	assert.equal(result.payload.messages[1].content[0].type, "image_url");
});

test("last resort omits only enough images and does not count discarded resizes", async () => {
	const state = createFitState();
	const input = payload(4_750_000, [image(), image(), image(20_000)]);
	const result = await fitCopilotPayload(input, state);
	assert.equal(result.omitted, 2);
	assert.equal(result.shrunk, 0);
	assert.equal(state.shrunkByKey.size, 0);
	assert.equal(result.afterBytes, Buffer.byteLength(JSON.stringify(result.payload)));
	assert.ok(result.afterBytes <= 4_800_000);
	assert.deepEqual(result.payload.messages[1].content.map((p) => p.type), ["text", "text", "image_url"]);
});

test("subsequent turns replay a byte-identical prefix", async () => {
	const state = createFitState();
	const input = payload(4_000_000, [image()], [image()]);
	const first = await fitCopilotPayload(input, state);
	assert.equal(state.omittedKeys.size, 1);
	assert.equal(state.shrunkByKey.size, 1);
	const next = await fitCopilotPayload({ messages: [...input.messages, { role: "user", content: "more" }] }, state);
	assert.equal(next.shrunk, 0);
	assert.equal(next.omitted, 0);
	assert.ok(JSON.stringify(next.payload.messages.slice(0, -1)) === JSON.stringify(first.payload.messages));
});

test("branching clears replay decisions, starting a session also clears cached resizes", async () => {
	const handlers = {};
	setup({ on: (name, fn) => (handlers[name] = fn) });
	const ctx = { model: { provider: "github-copilot", api: "openai-completions" } };
	const send = (payload) => handlers.before_provider_request({ payload }, ctx);
	const large = payload(4_000_000, [image()], [image()]);
	const branch = payload(0, [image()], [image()]);
	await send(large);
	const calls = api.calls;
	assert.deepEqual((await send(branch)).messages.slice(1).map((m) => m.content[0].type), ["text", "image_url"]);
	await handlers.session_tree();
	assert.ok((await send(branch)) === undefined);
	await send(large);
	assert.equal(api.calls, calls);
	await handlers.session_start();
	assert.ok((await send(branch)) === undefined);
	await send(large);
	assert.equal(api.calls, calls + 1);
});
