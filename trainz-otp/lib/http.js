import { getSecurityConfig, SECURITY_DEFAULTS } from './config.js';

/**
 * Shared HTTP & security helpers for Vercel serverless API routes.
 */

export const MAX_BODY_BYTES = SECURITY_DEFAULTS.http.maxBodyBytes; // 4 KB strict limit for OTP endpoints

export function setSecurityHeaders(res) {
  res.setHeader('Strict-Transport-Security', 'max-age=63072000; includeSubDomains; preload');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate');
  res.setHeader('Permissions-Policy', 'camera=(), microphone=(), geolocation=()');
}

export function setCorsHeaders(req, res) {
  const allowed = getSecurityConfig().http.allowedOrigins;
  const origin = req.headers?.origin;

  if (allowed.length === 0) {
    // Allow native mobile clients (no Origin header) and standard clients when unset
    if (origin) {
      res.setHeader('Access-Control-Allow-Origin', origin);
      res.setHeader('Vary', 'Origin');
    } else {
      res.setHeader('Access-Control-Allow-Origin', '*');
    }
  } else if (origin && allowed.includes(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }

  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Content-Type, Authorization, X-Firebase-AppCheck',
  );
  res.setHeader('Access-Control-Max-Age', '86400');
}

export function handlePreflight(req, res) {
  setSecurityHeaders(res);
  setCorsHeaders(req, res);
  if (req.method === 'OPTIONS') {
    res.status(204).end();
    return true;
  }
  return false;
}

/**
 * Enforces HTTPS using Vercel's trusted `x-forwarded-proto` header.
 * Can be disabled strictly for local HTTP dev via ENFORCE_HTTPS=false.
 */
export function enforceHttps(req, res) {
  if (!getSecurityConfig().http.enforceHttps) return true;

  const proto = String(req.headers?.['x-forwarded-proto'] || '').trim().toLowerCase();
  if (proto && proto !== 'https') {
    sendJson(res, 403, {
      ok: false,
      code: 'https_required',
      error: 'HTTPS is required for all API requests.',
    });
    return false;
  }
  return true;
}

export function sendJson(res, statusCode, payload) {
  setSecurityHeaders(res);
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  return res.status(statusCode).json(payload);
}

function sanitizeIp(raw) {
  if (typeof raw !== 'string') return 'unknown';
  const cleaned = raw.trim().slice(0, 64);
  // Allow IPv4, IPv6, and zone characters only
  return /^[0-9a-fA-F.:]+$/.test(cleaned) ? cleaned : 'unknown';
}

/**
 * Safely extracts the caller's IP address using trusted Vercel metadata first.
 */
export function getClientIp(req) {
  const vercelForwarded = req.headers?.['x-vercel-forwarded-for'];
  if (typeof vercelForwarded === 'string' && vercelForwarded.trim()) {
    return sanitizeIp(vercelForwarded.split(',')[0]);
  }

  const realIp = req.headers?.['x-real-ip'];
  if (typeof realIp === 'string' && realIp.trim()) {
    return sanitizeIp(realIp);
  }

  const forwarded = req.headers?.['x-forwarded-for'];
  if (typeof forwarded === 'string' && forwarded.trim()) {
    return sanitizeIp(forwarded.split(',')[0]);
  }
  if (Array.isArray(forwarded) && forwarded.length > 0) {
    return sanitizeIp(String(forwarded[0]).split(',')[0]);
  }

  return sanitizeIp(req.socket?.remoteAddress || 'unknown');
}

export class PayloadTooLargeError extends Error {
  constructor() {
    super('Request payload is too large.');
    this.statusCode = 413;
    this.code = 'payload_too_large';
  }
}

export class InvalidBodyError extends Error {
  constructor(message = 'Invalid JSON request body.') {
    super(message);
    this.statusCode = 400;
    this.code = 'invalid_body';
  }
}

/**
 * Reads and validates JSON body with strict size limits (default 4 KB).
 * Rejects arrays, primitives, and oversized payloads.
 */
export async function parseJsonBody(req, maxBytes = MAX_BODY_BYTES) {
  const contentLength = Number.parseInt(String(req.headers?.['content-length'] || ''), 10);
  if (Number.isFinite(contentLength) && contentLength > maxBytes) {
    throw new PayloadTooLargeError();
  }

  let parsed;
  if (req.body && typeof req.body === 'object') {
    const serializedBytes = Buffer.byteLength(JSON.stringify(req.body), 'utf8');
    if (serializedBytes > maxBytes) {
      throw new PayloadTooLargeError();
    }
    parsed = req.body;
  } else if (typeof req.body === 'string') {
    if (Buffer.byteLength(req.body, 'utf8') > maxBytes) {
      throw new PayloadTooLargeError();
    }
    if (!req.body.trim()) return {};
    try {
      parsed = JSON.parse(req.body);
    } catch {
      throw new InvalidBodyError();
    }
  } else {
    const chunks = [];
    let totalBytes = 0;
    for await (const chunk of req) {
      const buf = typeof chunk === 'string' ? Buffer.from(chunk) : chunk;
      totalBytes += buf.length;
      if (totalBytes > maxBytes) {
        throw new PayloadTooLargeError();
      }
      chunks.push(buf);
    }
    const raw = Buffer.concat(chunks).toString('utf8').trim();
    if (!raw) return {};
    try {
      parsed = JSON.parse(raw);
    } catch {
      throw new InvalidBodyError();
    }
  }

  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new InvalidBodyError('Request body must be a JSON object.');
  }

  return parsed;
}

/**
 * Strictly rejects unexpected fields to reduce attack surface.
 */
export function validateAllowedKeys(body, allowedKeys) {
  const allowed = new Set(allowedKeys);
  for (const key of Object.keys(body)) {
    if (!allowed.has(key)) {
      return { ok: false, error: 'Request contains unsupported fields.' };
    }
  }
  return { ok: true };
}
