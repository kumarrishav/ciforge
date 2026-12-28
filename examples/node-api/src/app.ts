import express from "express";
import { z } from "zod";
import { total } from "./cart.js";

const Cart = z.object({ items: z.array(z.object({ price: z.number().nonnegative(), qty: z.number().int().positive() })) });

export function createApp() {
  const app = express();
  app.use(express.json());
  app.get("/health", (_req, res) => { res.json({ ok: true }); });
  app.post("/total", (req, res) => {
    const cart = Cart.safeParse(req.body);
    if (!cart.success) { res.status(400).json({ error: "invalid cart" }); return; }
    res.json({ total: total(cart.data.items) });
  });
  return app;
}
