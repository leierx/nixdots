import { createHash } from "node:crypto";
import { type ExtensionAPI, type ResizedImage, resizeImage } from "@earendil-works/pi-coding-agent";

// GitHub Copilot's /chat/completions endpoint rejects bodies over 5 MiB (5,242,880 B) with HTTP 413
const MAX_BODY_BYTES = 4_800_000;
const TRIM_TARGET_BYTES = 3_400_000;
const PER_IMAGE_MAX_BYTES = 512 * 1024;
const MIN_IMAGE_BYTES = 32 * 1024;
const RESIZE_CACHE_LIMIT = 64;
const OMITTED_TEXT = "[Image omitted to stay under GitHub Copilot's 5 MiB request body limit; re-read if needed]";

type ImageUrlPart = { type: "image_url"; image_url: { url: string } };
type TextPart = { type: "text"; text: string };
type ContentPart = ImageUrlPart | TextPart | { type: string; [key: string]: unknown };
type ChatMessage = {
	role: string;
	content?: string | ContentPart[] | null;
	tool_call_id?: string;
	[key: string]: unknown;
};
export type CompletionsPayload = {
	messages: ChatMessage[];
	[key: string]: unknown;
};

type ResizeFn = (
	inputBytes: Uint8Array,
	mimeType: string,
	options?: { maxWidth?: number; maxHeight?: number; maxBytes?: number; jpegQuality?: number },
) => Promise<ResizedImage | null>;

type CachedImage = { mimeType: string; data: string };

export interface FitState {
	omittedKeys: Set<string>;
	shrunkByKey: Map<string, CachedImage>;
	resizeCache: Map<string, CachedImage | null>;
}

export interface FitResult {
	payload: CompletionsPayload | undefined;
	shrunk: number;
	omitted: number;
	beforeBytes: number;
	afterBytes: number;
}

interface ImageRef {
	msgIdx: number;
	partIdx: number;
	key: string;
	hash: string;
	origMimeType: string;
	origData: string;
	currentMimeType: string;
	currentData: string;
	omitted: boolean;
}

export function createFitState(): FitState {
	return {
		omittedKeys: new Set(),
		shrunkByKey: new Map(),
		resizeCache: new Map(),
	};
}

function isCompletionsPayload(value: unknown): value is CompletionsPayload {
	return typeof value === "object" && value !== null && Array.isArray((value as CompletionsPayload).messages);
}

function shortHash(value: string): string {
	return createHash("sha256").update(value).digest("hex").slice(0, 16);
}

function parseDataUrl(url: string): CachedImage | null {
	if (!url.startsWith("data:")) return null;
	const marker = ";base64,";
	const idx = url.indexOf(marker);
	if (idx === -1) return null;
	const mimeType = url.slice(5, idx);
	if (!mimeType.startsWith("image/")) return null;
	return { mimeType, data: url.slice(idx + marker.length) };
}

function toDataUrl(mimeType: string, data: string): string {
	return `data:${mimeType};base64,${data}`;
}

function payloadByteLength(payload: CompletionsPayload): number {
	return Buffer.byteLength(JSON.stringify(payload), "utf8");
}

function collectImageRefs(messages: ChatMessage[]): ImageRef[] {
	const refs: ImageRef[] = [];
	const seen = new Map<string, number>();

	for (let msgIdx = 0; msgIdx < messages.length; msgIdx++) {
		const msg = messages[msgIdx];
		if (msg?.role !== "user" || !Array.isArray(msg.content)) continue;

		const prev = msgIdx > 0 ? messages[msgIdx - 1] : undefined;
		let scope: string;
		if (prev?.role === "tool" && typeof prev.tool_call_id === "string") {
			scope = `tool:${prev.tool_call_id}`;
		} else {
			const text = msg.content
				.filter((p): p is TextPart => p?.type === "text" && typeof p.text === "string")
				.map((p) => p.text)
				.join("\n");
			scope = `user:${shortHash(text)}`;
		}

		for (let partIdx = 0; partIdx < msg.content.length; partIdx++) {
			const part = msg.content[partIdx];
			if (part?.type !== "image_url") continue;
			const url = (part as ImageUrlPart).image_url?.url;
			if (typeof url !== "string") continue;
			const parsed = parseDataUrl(url);
			if (!parsed) continue;

			const hash = shortHash(parsed.data);
			const baseKey = `${scope}:${partIdx}:${hash}`;
			const dup = seen.get(baseKey) ?? 0;
			seen.set(baseKey, dup + 1);
			const key = dup === 0 ? baseKey : `${baseKey}#${dup}`;

			refs.push({
				msgIdx,
				partIdx,
				key,
				hash,
				origMimeType: parsed.mimeType,
				origData: parsed.data,
				currentMimeType: parsed.mimeType,
				currentData: parsed.data,
				omitted: false,
			});
		}
	}

	return refs;
}

async function cachedResize(
	state: FitState,
	ref: ImageRef,
	options: { maxWidth: number; maxHeight: number; maxBytes: number; jpegQuality: number },
	resize: ResizeFn,
): Promise<CachedImage | null> {
	const cacheKey = `${ref.hash}:${options.maxWidth}:${options.maxHeight}:${options.maxBytes}:${options.jpegQuality}`;
	if (state.resizeCache.has(cacheKey)) {
		return state.resizeCache.get(cacheKey) ?? null;
	}

	const resized = await resize(Buffer.from(ref.origData, "base64"), ref.origMimeType, options);
	const entry = resized && resized.data.length < ref.origData.length ? { mimeType: resized.mimeType, data: resized.data } : null;

	if (state.resizeCache.size >= RESIZE_CACHE_LIMIT) {
		const oldest = state.resizeCache.keys().next().value;
		if (oldest !== undefined) state.resizeCache.delete(oldest);
	}
	state.resizeCache.set(cacheKey, entry);
	return entry;
}

export async function fitCopilotPayload(
	payload: CompletionsPayload,
	state: FitState,
	resize: ResizeFn = resizeImage,
): Promise<FitResult> {
	const refs = collectImageRefs(payload.messages);
	if (refs.length === 0) {
		return { payload: undefined, shrunk: 0, omitted: 0, beforeBytes: 0, afterBytes: 0 };
	}

	if (state.omittedKeys.size === 0 && state.shrunkByKey.size === 0) {
		const initialBytes = payloadByteLength(payload);
		if (initialBytes <= MAX_BODY_BYTES) {
			return { payload: undefined, shrunk: 0, omitted: 0, beforeBytes: initialBytes, afterBytes: initialBytes };
		}
	}

	let working: CompletionsPayload = payload;
	let messagesCopied = false;
	const clonedMsgIndices = new Set<number>();
	let modified = false;

	const setPart = (msgIdx: number, partIdx: number, part: ContentPart): void => {
		if (!messagesCopied) {
			working = { ...payload, messages: payload.messages.slice() };
			messagesCopied = true;
		}
		if (!clonedMsgIndices.has(msgIdx)) {
			const origMsg = working.messages[msgIdx];
			const origContent = Array.isArray(origMsg.content) ? origMsg.content.slice() : [];
			working.messages[msgIdx] = { ...origMsg, content: origContent };
			clonedMsgIndices.add(msgIdx);
		}
		(working.messages[msgIdx].content as ContentPart[])[partIdx] = part;
		modified = true;
	};

	const omitRef = (ref: ImageRef): void => {
		setPart(ref.msgIdx, ref.partIdx, { type: "text", text: OMITTED_TEXT });
		ref.omitted = true;
	};

	const applyImage = (ref: ImageRef, img: CachedImage): void => {
		setPart(ref.msgIdx, ref.partIdx, {
			type: "image_url",
			image_url: { url: toDataUrl(img.mimeType, img.data) },
		});
		ref.currentMimeType = img.mimeType;
		ref.currentData = img.data;
	};

	// Replay prior turn decisions first so the prompt prefix stays byte-identical for caching
	for (const ref of refs) {
		if (state.omittedKeys.has(ref.key)) {
			omitRef(ref);
		} else {
			const prevShrunk = state.shrunkByKey.get(ref.key);
			if (prevShrunk) applyImage(ref, prevShrunk);
		}
	}

	let currentBytes = payloadByteLength(working);
	const beforeBytes = currentBytes;
	if (currentBytes <= MAX_BODY_BYTES) {
		return {
			payload: modified ? working : undefined,
			shrunk: 0,
			omitted: 0,
			beforeBytes,
			afterBytes: currentBytes,
		};
	}

	const shrunkKeys = new Set<string>();
	let newlyOmitted = 0;
	const active = (): ImageRef[] => refs.filter((r) => !r.omitted);

	const omitImage = (ref: ImageRef): void => {
		omitRef(ref);
		state.omittedKeys.add(ref.key);
		state.shrunkByKey.delete(ref.key);
		shrunkKeys.delete(ref.key);
		newlyOmitted++;
	};

	const dropOldestBeforeLast = (targetBytes: number): void => {
		const remaining = active();
		if (remaining.length === 0) return;
		const lastMsgIdx = remaining[remaining.length - 1].msgIdx;
		let estBytes = currentBytes;

		for (const ref of remaining) {
			if (ref.msgIdx >= lastMsgIdx || estBytes <= targetBytes) break;
			const oldUrlLen = toDataUrl(ref.currentMimeType, ref.currentData).length;
			omitImage(ref);
			estBytes -= Math.max(0, oldUrlLen - OMITTED_TEXT.length);
			if (estBytes <= targetBytes) {
				currentBytes = payloadByteLength(working);
				estBytes = currentBytes;
			}
		}
		currentBytes = payloadByteLength(working);
	};

	// Pre-drop older images that exceed budget even if every image compresses to PER_IMAGE_MAX_BYTES
	const initialActive = active();
	let projectedBytes =
		currentBytes -
		initialActive.reduce((sum, r) => sum + Math.max(0, r.currentData.length - PER_IMAGE_MAX_BYTES), 0);
	if (projectedBytes > MAX_BODY_BYTES && initialActive.length > 0) {
		const lastMsgIdx = initialActive[initialActive.length - 1].msgIdx;
		for (const ref of initialActive) {
			if (ref.msgIdx >= lastMsgIdx || projectedBytes <= TRIM_TARGET_BYTES) break;
			const projectedUrlLen =
				toDataUrl(ref.currentMimeType, "").length + Math.min(ref.currentData.length, PER_IMAGE_MAX_BYTES);
			omitImage(ref);
			projectedBytes -= Math.max(0, projectedUrlLen - OMITTED_TEXT.length);
		}
		currentBytes = payloadByteLength(working);
	}

	for (const ref of active()) {
		if (ref.currentData.length <= PER_IMAGE_MAX_BYTES) continue;
		const shrunk = await cachedResize(
			state,
			ref,
			{ maxWidth: 2000, maxHeight: 2000, maxBytes: PER_IMAGE_MAX_BYTES, jpegQuality: 80 },
			resize,
		);
		if (shrunk && shrunk.data.length < ref.currentData.length) {
			applyImage(ref, shrunk);
			state.shrunkByKey.set(ref.key, shrunk);
			shrunkKeys.add(ref.key);
		}
	}
	if (shrunkKeys.size > 0) {
		currentBytes = payloadByteLength(working);
	}

	if (currentBytes > MAX_BODY_BYTES) {
		dropOldestBeforeLast(TRIM_TARGET_BYTES);
	}

	if (currentBytes > MAX_BODY_BYTES) {
		const remaining = active();
		if (remaining.length > 0) {
			const imageBytes = remaining.reduce(
				(sum, r) => sum + toDataUrl(r.currentMimeType, r.currentData).length,
				0,
			);
			const nonImageBytes = currentBytes - imageBytes;
			const available = MAX_BODY_BYTES - nonImageBytes - 64 * 1024;
			if (available > 0) {
				const perImageMax = Math.max(MIN_IMAGE_BYTES, Math.floor(available / remaining.length));
				let shrunkInPass3 = false;
				for (const ref of remaining) {
					if (ref.currentData.length <= perImageMax) continue;
					const shrunk = await cachedResize(
						state,
						ref,
						{ maxWidth: 1600, maxHeight: 1600, maxBytes: perImageMax, jpegQuality: 70 },
						resize,
					);
					if (shrunk && shrunk.data.length < ref.currentData.length) {
						applyImage(ref, shrunk);
						state.shrunkByKey.set(ref.key, shrunk);
						shrunkKeys.add(ref.key);
						shrunkInPass3 = true;
					}
				}
				if (shrunkInPass3) {
					currentBytes = payloadByteLength(working);
				}
			}
		}
	}

	if (currentBytes > MAX_BODY_BYTES) {
		const omittedBytes = Buffer.byteLength(JSON.stringify({ type: "text", text: OMITTED_TEXT }));
		const remaining = active().map((ref) => {
			const part = (working.messages[ref.msgIdx].content as ContentPart[])[ref.partIdx];
			const savings = Buffer.byteLength(JSON.stringify(part)) - omittedBytes;
			return { ref, savings };
		});
		const maxSavings = remaining.reduce((sum, { savings }) => sum + Math.max(0, savings), 0);
		if (currentBytes - maxSavings <= MAX_BODY_BYTES) {
			let estBytes = currentBytes;
			for (const { ref, savings } of remaining) {
				if (savings <= 0) continue;
				omitImage(ref);
				estBytes -= savings;
				if (estBytes <= MAX_BODY_BYTES) break;
			}
			currentBytes = payloadByteLength(working);
		}
	}

	return {
		payload: modified ? working : undefined,
		shrunk: shrunkKeys.size,
		omitted: newlyOmitted,
		beforeBytes,
		afterBytes: currentBytes,
	};
}

function formatMiB(bytes: number): string {
	return `${(bytes / (1024 * 1024)).toFixed(2)} MiB`;
}

export default function (pi: ExtensionAPI) {
	let state = createFitState();

	pi.on("session_start", () => {
		state = createFitState();
	});

	const clearDecisions = () => {
		state.omittedKeys.clear();
		state.shrunkByKey.clear();
	};
	pi.on("session_compact", clearDecisions);
	pi.on("session_tree", clearDecisions);

	pi.on("before_provider_request", async (event, ctx) => {
		if (ctx.model?.provider !== "github-copilot" || ctx.model?.api !== "openai-completions") {
			return undefined;
		}
		if (!isCompletionsPayload(event.payload)) {
			return undefined;
		}

		const result = await fitCopilotPayload(event.payload, state);
		if (ctx.hasUI && (result.shrunk > 0 || result.omitted > 0)) {
			const actions: string[] = [];
			if (result.shrunk > 0) actions.push(`compressed ${result.shrunk}`);
			if (result.omitted > 0) actions.push(`omitted ${result.omitted}`);
			ctx.ui.notify(
				`copilot-body-limit: ${actions.join(", ")} image(s) (${formatMiB(result.beforeBytes)} -> ${formatMiB(result.afterBytes)})`,
				"info",
			);
		}
		return result.payload;
	});
}
