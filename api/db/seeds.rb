# Idempotent synthetic demo data. Safe to run on every deploy.
puts DemoSeed.run!.to_json
# Decision layer: units, labeled requests and the trained classifier (also idempotent).
puts DecisionSeed.run!.to_json
