#!/usr/bin/env node
import readline from "node:readline";
import { JsonRpcRequest, handleMcpRequest } from "./server";

const rl = readline.createInterface({
  input: process.stdin,
  crlfDelay: Infinity
});

rl.on("line", (line: string) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  try {
    const req = JSON.parse(trimmed) as JsonRpcRequest;
    const resp = handleMcpRequest(req);
    if (resp) {
      process.stdout.write(`${JSON.stringify(resp)}\n`);
    }
  } catch (err) {
    process.stdout.write(
      `${JSON.stringify({
        jsonrpc: "2.0",
        id: null,
        error: { code: -32700, message: `Parse error: ${(err as Error).message}` }
      })}\n`
    );
  }
});
