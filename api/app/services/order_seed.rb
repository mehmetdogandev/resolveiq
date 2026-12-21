# Synthetic orders for the demo customers. Deterministic per customer (seeded random), and
# idempotent: a customer who already has orders is left alone unless a product they have a
# ticket about is missing, in which case that one order is added.
module OrderSeed
  CARRIERS = [ "Northforge Kargo", "HızlıTaşı Lojistik", "Anadolu Ekspres" ].freeze
  PRICES = Hash.new(1490).merge(
    "vc20_drill" => 4290, "pc5_battery" => 2190, "qc2_charger" => 1290, "ig115_grinder" => 2790, "cs18_saw" => 4890,
    "lm40_mower" => 9990, "tb22_toolbox" => 1590, "wl10_worklight" => 890, "bs50_bitset" => 490
  ).freeze
  # Products with a manual go first, so most demo questions have both a record and a document.
  CORE = %w[pc5_battery qc2_charger vc20_drill cs18_saw ig115_grinder lm40_mower tb22_toolbox].freeze

  module_function

  def run!
    created = 0
    Customer.find_each do |customer|
      rng = Random.new(customer.id * 7919)
      wanted = customer.tickets.where.not(product: nil).distinct.pluck(:product)
      if customer.orders.none?
        # Everybody has a PC-5 delivered a few days ago (inside the return window), an older QC-2
        # (in warranty), one order still on the road and one from last year; products the customer
        # has written about were delivered some time in between.
        build(customer, "pc5_battery", rng.rand(7..10), rng)
        build(customer, "qc2_charger", rng.rand(90..300), rng)
        (wanted - %w[pc5_battery qc2_charger]).each { |product| build(customer, product, rng.rand(20..300), rng) }
        rest = Catalog::BUILTIN_PRODUCTS.keys - wanted - %w[pc5_battery qc2_charger]
        road, old = rest.sample(2, random: rng)
        build(customer, road, rng.rand(1..2), rng, on_the_road: true)
        build(customer, old, rng.rand(330..420), rng)
        created += customer.orders.count
      else
        (wanted - customer.orders.pluck(:product)).each { |product| created += 1 if build(customer, product, rng.rand(60..300), rng) }
      end
    end
    { orders: Order.count, created: created }
  end

  def reset!
    Order.delete_all
    run!
  end

  # age_days: how long ago the order was placed.
  def build(customer, product, age_days, rng, on_the_road: false)
    ordered = age_days.days.ago.change(hour: rng.rand(9..21), min: rng.rand(0..59))
    shipped = ordered + rng.rand(1..2).days
    delivered = shipped + rng.rand(1..3).days
    status = if on_the_road then (shipped <= Time.current ? "shipped" : "preparing")
             elsif delivered <= Time.current then "delivered"
             else "shipped"
             end
    sequence = (Order.maximum(:id).to_i + 1)
    Order.create!(
      customer: customer, product: product, quantity: 1, total: PRICES[product],
      number: format("NF-%d-%06d", ordered.year, 1000 + sequence), status: status, ordered_at: ordered,
      shipped_at: (shipped if status != "preparing" && shipped <= Time.current),
      delivered_at: (delivered if status == "delivered"),
      carrier: (CARRIERS.sample(random: rng) if status != "preparing"),
      tracking_number: (format("NFK%010d", rng.rand(10**10)) if status != "preparing"),
      invoice_number: format("NFT%d%07d", ordered.year, 5000 + sequence)
    )
  end
end
