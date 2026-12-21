require "test_helper"

class DecisionUnitsTest < ActiveSupport::TestCase
  GOOD_FIELDS = { "birim" => "teknik_destek", "cevaplayan" => "insan", "oncelik" => "orta", "risk" => "yok", "cevap_dokumanda_var_mi" => "hayir" }.freeze
  GOOD_CONF = GOOD_FIELDS.keys.index_with { 0.9 }.freeze

  # Minimal provider double implementing the DecisionProvider interface.
  class FakeProvider
    attr_reader :calls

    def initialize(name, responses, available: true)
      @name = name
      @responses = responses
      @available = available
      @calls = 0
    end

    attr_reader :name

    def kind = "test"
    def model_name = "fake-#{@name}"
    def available? = @available ? [ true, nil ] : [ false, "kapalı" ]

    def decide(text:, context: {})
      response = @responses[[ @calls, @responses.size - 1 ].min]
      @calls += 1
      raise response if response.is_a?(Exception)

      Decision::Result.new(fields: response[:fields], confidences: response[:confidences], provider: @name,
                           model: model_name, latency_ms: 1, tokens_in: 0, tokens_out: 0, cost_usd: 0, explanation: {})
    end
  end

  def with_providers(map)
    with_stub(Decision::Providers, :build, ->(name) { map.fetch(name) }) { yield }
  end

  test "schema accepts only listed options and confidences in 0..1" do
    assert_empty Decision::Schema.errors(GOOD_FIELDS, GOOD_CONF)
    errors = Decision::Schema.errors(GOOD_FIELDS.merge("birim" => "pazarlama"), GOOD_CONF.merge("risk" => 1.4))
    assert(errors.any? { |e| e.start_with?("birim") })
    assert(errors.any? { |e| e.start_with?("risk") })
    assert Decision::Schema.errors({}, {}).size >= 5
  end

  test "classifier training is deterministic and learns separable classes" do
    texts = []
    labels = []
    12.times do |i|
      texts << "kargom gelmedi siparis teslimat gecikti takip numarasi #{i}"
      labels << GOOD_FIELDS.merge("birim" => "siparis_kargo")
      texts << "matkap calismiyor ariza motor ses yapiyor bozuldu #{i}"
      labels << GOOD_FIELDS.merge("birim" => "teknik_destek")
      texts << "fatura yanlis kesilmis odeme iki kez cekildi #{i}"
      labels << GOOD_FIELDS.merge("birim" => "muhasebe_fatura")
    end
    first = Decision::Classifier::Trainer.fit(texts, labels)
    second = Decision::Classifier::Trainer.fit(texts, labels)
    assert_equal first, second, "same data + same seed must give identical weights"

    predictor = Decision::Classifier::Predictor.new(first)
    out = predictor.predict("Siparişim hâlâ gelmedi, kargo takip numarası çalışmıyor")
    assert_equal "siparis_kargo", out[:fields]["birim"]
    assert_operator out[:confidences]["birim"], :>, 0.5
    assert_in_delta 1.0, out[:distributions]["birim"].values.sum, 0.01
    assert out[:top_terms].any?, "explanation terms are returned"
    assert_equal "muhasebe_fatura", predictor.predict("faturam yanlış kesilmiş").dig(:fields, "birim")
  end

  test "rule layer forces risk and hand-off for legal, safety, abuse and spam" do
    legal = Decision::RuleLayer.call("Avukatımla görüştüm, dava açacağım.")
    assert legal.handoff?
    assert_equal "var", legal.forced["risk"]
    assert_equal "acil", legal.forced["oncelik"]

    safety = Decision::RuleLayer.call("Şarj cihazından KIVILCIM çıktı")
    assert_includes safety.hits.map { |h| h["id"] }, "safety_hazard"

    spam = Decision::RuleLayer.call("SEO hizmeti ve backlink paketi, hemen tıklayın")
    assert_equal "diger", spam.forced["birim"]

    assert Decision::RuleLayer.call("ok").handoff?, "too-short text is handed off"
    clean = Decision::RuleLayer.call("VC-20 matkapta darbe modunu nasıl açarım?")
    refute clean.handoff?
    assert_empty clean.forced
  end

  test "safety policy hands off on low confidence, diger, risk and never lets a doubtful bot answer through" do
    none = Decision::RuleLayer::Outcome.new(hits: [], forced: {}, reasons: [])
    call = ->(fields, conf, **opts) { Decision::SafetyPolicy.call(fields: fields, confidences: conf, rule_outcome: none, min_confidence: 0.6, bot_min_confidence: 0.75, **opts) }

    refute call.(GOOD_FIELDS, GOOD_CONF).handoff?
    assert call.(GOOD_FIELDS, GOOD_CONF.merge("birim" => 0.4)).handoff?
    assert call.(GOOD_FIELDS.merge("birim" => "diger"), GOOD_CONF).handoff?
    assert call.(GOOD_FIELDS.merge("risk" => "var"), GOOD_CONF).handoff?
    assert call.(GOOD_FIELDS, GOOD_CONF, chain_failure: "schema_invalid").handoff?

    bot = GOOD_FIELDS.merge("cevaplayan" => "bot", "cevap_dokumanda_var_mi" => "evet")
    ok = call.(bot, GOOD_CONF)
    refute ok.handoff?
    assert_equal "bot", ok.fields["cevaplayan"]

    unsure = call.(bot, GOOD_CONF.merge("cevaplayan" => 0.6))
    assert unsure.handoff?
    assert_equal "insan", unsure.fields["cevaplayan"]

    no_doc = call.(bot.merge("cevap_dokumanda_var_mi" => "hayir"), GOOD_CONF)
    assert_equal "insan", no_doc.fields["cevaplayan"]

    risky_bot = call.(bot.merge("risk" => "var"), GOOD_CONF)
    assert_equal "insan", risky_bot.fields["cevaplayan"]
  end

  test "chain falls back to the next provider on quota, error and unavailability" do
    good = { fields: GOOD_FIELDS, confidences: GOOD_CONF }
    gemini = FakeProvider.new("gemini", [ Llm::RateLimited.new("429") ])
    ollama = FakeProvider.new("ollama", [ good ], available: false)
    classifier = FakeProvider.new("classifier", [ good ])
    with_providers("gemini" => gemini, "ollama" => ollama, "classifier" => classifier) do
      outcome = Decision::Chain.new(names: %w[gemini ollama classifier]).call(text: "x")
      assert_equal "classifier", outcome.result.provider
      assert_nil outcome.failure
      assert_equal %w[quota unavailable ok], outcome.attempts.map { |a| a["status"] }
      assert_equal 0, ollama.calls
    end
  end

  test "chain retries an out-of-schema answer once, then sends the request to a human" do
    bad = { fields: GOOD_FIELDS.merge("birim" => "uydurma_birim"), confidences: GOOD_CONF }
    good = { fields: GOOD_FIELDS, confidences: GOOD_CONF }

    recovers = FakeProvider.new("gemini", [ bad, good ])
    with_providers("gemini" => recovers) do
      outcome = Decision::Chain.new(names: %w[gemini]).call(text: "x")
      assert_equal 2, recovers.calls
      assert_equal "teknik_destek", outcome.result.fields["birim"]
    end

    stubborn = FakeProvider.new("gemini", [ bad ])
    never = FakeProvider.new("classifier", [ good ])
    with_providers("gemini" => stubborn, "classifier" => never) do
      outcome = Decision::Chain.new(names: %w[gemini classifier]).call(text: "x")
      assert_nil outcome.result
      assert_equal "schema_invalid", outcome.failure
      assert_equal 2, stubborn.calls, "exactly one retry"
      assert_equal 0, never.calls, "an invalid answer is not papered over by another provider"
    end
  end

  test "chain reports failure when every provider is down" do
    with_providers("gemini" => FakeProvider.new("gemini", [ Llm::Error.new("timeout") ])) do
      outcome = Decision::Chain.new(names: %w[gemini]).call(text: "x")
      assert_equal "all_providers_failed", outcome.failure
    end
  end

  test "gemini response schema drops unsupported keywords and keeps enums" do
    schema = Llm::GeminiClient.response_schema(Decision::Schema::LLM_SCHEMA)
    refute_includes schema.to_json, "additionalProperties"
    assert_equal Decision::Schema::FIELDS["birim"], schema.dig("properties", "birim", "enum")
    nullable = Llm::GeminiClient.response_schema({ type: %w[integer null] })
    assert_equal({ "nullable" => true, "type" => "integer" }, nullable)
  end

  test "ai settings validate input and default to the legacy flow under test" do
    assert_equal "legacy", AiSettings.decision_flow
    AiSettings.update!({ "decision_flow" => "new", "decision_chain" => %w[ollama classifier], "min_confidence" => "0.7" })
    assert_equal "new", AiSettings.decision_flow
    assert_equal %w[ollama classifier], AiSettings.decision_chain
    assert_in_delta 0.7, AiSettings.min_confidence
    assert_raises(ArgumentError) { AiSettings.update!({ "decision_chain" => %w[gpt5] }) }
    assert_raises(ArgumentError) { AiSettings.update!({ "decision_flow" => "canary" }) }
    assert_raises(ArgumentError) { AiSettings.update!({ "decision_strategy" => "random" }) }
    assert_raises(ArgumentError) { AiSettings.update!({ "min_confidence" => "1.5" }) }
    AiSettings.update!({ "decision_flow" => "shadow", "decision_strategy" => "majority" })
    assert_equal "shadow", AiSettings.decision_flow
    assert_equal "majority", AiSettings.decision_strategy
  end

  test "majority vote: most voted option wins, confidence is the vote share, split votes go to a human" do
    sikayet = GOOD_FIELDS.merge("birim" => "sikayet")
    a = FakeProvider.new("classifier", [ { fields: GOOD_FIELDS, confidences: GOOD_CONF } ])
    b = FakeProvider.new("gemini", [ { fields: sikayet, confidences: GOOD_CONF } ])
    c = FakeProvider.new("ollama", [ { fields: GOOD_FIELDS, confidences: GOOD_CONF } ])
    down = FakeProvider.new("openai", [ Llm::RateLimited.new("429") ])
    with_providers("classifier" => a, "gemini" => b, "ollama" => c, "openai" => down) do
      outcome = Decision::Chain.new(names: %w[classifier gemini ollama openai], strategy: "majority").call(text: "x")
      assert_equal "majority", outcome.result.provider
      assert_equal "teknik_destek", outcome.result.fields["birim"]
      assert_in_delta 0.6667, outcome.result.confidences["birim"], 0.001
      assert_equal 1.0, outcome.result.confidences["risk"]
      assert_includes outcome.result.model, "fake-gemini"
      assert_equal 3, outcome.result.explanation["votes"].size
      assert_equal %w[ok ok ok quota], outcome.attempts.map { |x| x["status"] }
    end

    with_providers("classifier" => a, "gemini" => b) do
      split = Decision::Chain.new(names: %w[classifier gemini], strategy: "majority").call(text: "x").result
      assert_equal 0.5, split.confidences["birim"]
      verdict = Decision::SafetyPolicy.call(fields: split.fields, confidences: split.confidences,
                                            rule_outcome: Decision::RuleLayer.call("matkap hakkinda bir sorum var"))
      assert verdict.handoff?, "a 1-1 split must not be applied automatically"
    end

    with_providers("classifier" => a, "openai" => down) do
      single = Decision::Chain.new(names: %w[classifier openai], strategy: "majority").call(text: "x").result
      assert_equal "classifier", single.provider, "one voter keeps its own identity and confidence"
    end
  end

  test "embedding classifier trains on vectors, predicts with a stubbed embedder and names similar examples" do
    axis = { "siparis_kargo" => 0, "teknik_destek" => 1 }
    rows = []
    10.times do |i|
      axis.each_key do |birim|
        rows << DecisionExample.create!(text: "#{birim} ornek #{i}", split: "train", source: "seed", **GOOD_FIELDS.merge("birim" => birim).symbolize_keys)
      end
    end
    embedder = lambda do |texts|
      texts.map { |t| v = Array.new(4, 0.01); v[t.include?("siparis") || t.include?("kargo") ? 0 : 1] = 1.0; v }
    end
    Decision::Embedder.test_embedder = embedder
    model = Decision::Classifier::EmbeddingTrainer.train!(examples: rows)
    assert_equal "embedding", model.feature_type
    assert_equal Decision::Embedder.identity, model.payload["embedding"]
    assert_nil DecisionModel.current, "the tf-idf slot is untouched"

    provider = Decision::Providers.build("embedding")
    assert_equal [ true, nil ], provider.available?
    result = provider.decide(text: "kargo nerede")
    assert_equal "siparis_kargo", result.fields["birim"]
    assert_empty result.schema_errors
    assert_equal "embedding", result.explanation["kind"]
    assert_equal 3, result.explanation["similar_examples"].size
    assert_equal "Sipariş ve Kargo", result.explanation["similar_examples"].first["birim"]
  ensure
    Decision::Embedder.test_embedder = nil
    Decision::Classifier::EmbeddingStore.reset!
  end
end
