import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { test } from "node:test";
import { createApp } from "../src/app.js";
import { total } from "../src/cart.js";

test("adds up a cart", () => {
  assert.equal(total([{ price: 2, qty: 3 }, { price: 1, qty: 1 }]), 7);
});

test("serves totals over http", async () => {
  const server = createApp().listen(0);
  const { port } = server.address() as AddressInfo;
  const res = await fetch(`http://localhost:${port}/total`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ items: [{ price: 5, qty: 2 }] }),
  });
  assert.deepEqual(await res.json(), { total: 10 });
  server.close();
});
