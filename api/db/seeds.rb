# Idempotent synthetic demo data. Safe to run on every deploy.
puts DemoSeed.run!.to_json
# Decision layer: units, labeled requests and the trained classifier (also idempotent).
puts DecisionSeed.run!.to_json
# Product manuals and policies (PDF) the bot answers from (idempotent by SHA-256).
puts DocumentSeed.run!.to_json
# Synthetic orders the bot looks up instead of asking the customer (idempotent).
puts OrderSeed.run!.to_json
