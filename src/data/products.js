export const PRODUCTS = [
  {
    id: 'risol-mayo',
    name: 'Risol Mayo',
    badge: 'Signature Savory',
    description: 'Kulit renyah keemasan berpadu smoked beef gurih, telur, dan creamy mayo racikan khas Tigara.',
    price: 15000,
    unit: 'box isi 4',
    variants: ['Original', 'Spicy', 'Mix'],
    image: '/images/products/risol-4pcs.webp',
  },
  {
    id: 'coffee-bun',
    name: 'Coffee Bun',
    badge: 'Freshly Baked',
    description: 'Roti lembut beraroma kopi pekat dengan lelehan mentega gurih di dalamnya.',
    price: 12000,
    unit: 'pcs',
    variants: [],
    image: '/images/products/coffee-bun.webp',
  },
  {
    id: 'matcha',
    name: 'Matcha Latte',
    badge: 'Matcha Latte',
    description: 'Matcha dengan susu segar, disajikan dingin.',
    price: 16000,
    unit: 'cup',
    variants: [],
    image: '/images/products/matcha.webp',
  },
  {
    id: 'matcha-vanilla',
    name: 'Vanilla Matcha Latte',
    badge: 'Vanilla Matcha Latte',
    description: 'Matcha dengan susu segar dan sirup vanila, disajikan dingin.',
    price: 16000,
    unit: 'cup',
    variants: [],
    image: '/images/products/matcha.webp',
  },
  {
    id: 'paket-hemat',
    name: 'Paket Hemat Coffee Bun + Matcha',
    badge: 'Paket Hemat',
    description: 'Satu Coffee Bun plus satu Matcha Latte pilihanmu. Harga paket, lebih murah dari beli satuan.',
    price: 25000,
    unit: 'paket',
    variants: ['Matcha Latte', 'Vanilla Matcha Latte'],
    image: '/images/products/coffee-bun.webp',
  },
];

export const productById = new Map(PRODUCTS.map((product) => [product.id, product]));

// Hemat dihitung, bukan ditulis: 12.000 + 16.000 - 25.000.
export const PACKAGE_SAVINGS = productById.get('coffee-bun').price + productById.get('matcha').price - productById.get('paket-hemat').price;
