import test from 'node:test';
import assert from 'node:assert/strict';
import { sanitizeCart, cartTotal } from '../src/scripts/cart.js';
import { PACKAGE_SAVINGS } from '../src/data/products.js';

test('sanitizeCart keeps a catalog product with a valid variant', () => {
  assert.deepEqual(
    sanitizeCart([{ productId: 'risol-mayo', variant: 'Spicy', quantity: 2 }]),
    [{ productId: 'risol-mayo', variant: 'Spicy', quantity: 2 }]
  );
});

test('sanitizeCart drops unknown products and invalid variants', () => {
  assert.deepEqual(
    sanitizeCart([
      { productId: 'risol-mayo', variant: 'Nope', quantity: 1 },
      { productId: 'coffee-bun', variant: 'Weird', quantity: 1 },
      { productId: 'unknown', variant: null, quantity: 1 },
    ]),
    [{ productId: 'coffee-bun', variant: null, quantity: 1 }]
  );
});

test('sanitizeCart tolerates malformed entries', () => {
  assert.deepEqual(sanitizeCart(null), []);
  assert.deepEqual(
    sanitizeCart([null, {}, { productId: 'matcha' }]),
    [{ productId: 'matcha', variant: null }]
  );
});

test('cart keeps the bundle variant and totals it at Rp 25.000', () => {
  assert.equal(cartTotal([{ key: 'paket-hemat:Vanilla Matcha Latte', productId: 'paket-hemat', variant: 'Vanilla Matcha Latte', quantity: 2 }]), 50000);
  assert.deepEqual(sanitizeCart([{ productId: 'paket-hemat', variant: 'Matcha Latte', quantity: 1 }]), [{ productId: 'paket-hemat', variant: 'Matcha Latte', quantity: 1 }]);
  assert.deepEqual(sanitizeCart([{ productId: 'paket-hemat', variant: 'Original', quantity: 1 }]), []);
  assert.equal(PACKAGE_SAVINGS, 3000);
});
