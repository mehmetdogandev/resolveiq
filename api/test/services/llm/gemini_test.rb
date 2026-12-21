require "test_helper"

# No network: GeminiClient#request is replaced with scripted HTTP responses.
class GeminiTest < ActiveSupport::TestCase
  SCHEMA = { type: "object", additionalProperties: false, required: %w[answer],
             properties: { answer: { type: %w[string null], enum: [ "yes", "no", nil ] } } }.freeze

  setup { Llm::GeminiModels.reset_cooldowns! }
  teardown { Llm::GeminiModels.reset_cooldowns! }

  test "a model that failed is skipped while it cools down, and tried again when nothing else is left" do
    ENV["GEMINI_DECISION_MODELS"] = "slow,fast"
    Llm::GeminiModels.cool_down!("slow")
    assert_equal %w[fast], Llm::GeminiModels.healthy_chain(:decision)
    Llm::GeminiModels.cool_down!("fast")
    assert_equal %w[slow fast], Llm::GeminiModels.healthy_chain(:decision), "every model cooling down -> try them all"
  ensure
    ENV.delete("GEMINI_DECISION_MODELS")
  end

  FakeResponse = Struct.new(:code, :body) do
    def is_a?(klass) = klass == Net::HTTPSuccess ? code == "200" : super
  end

  def ok(data, model: "m")
    FakeResponse.new("200", { candidates: [ { content: { parts: [ { text: data.to_json } ] } } ], modelVersion: model,
                              usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5 } }.to_json)
  end

  def error(code, status, message = "x")
    FakeResponse.new(code.to_s, { error: { code: code, status: status, message: message } }.to_json)
  end

  # Scripts responses per model id; records every request payload.
  def with_gemini(script)
    calls = []
    original = Llm::GeminiClient.instance_method(:request)
    Llm::GeminiClient.send(:define_method, :request) do |_klass, url, payload|
      model_id = url[%r{models/([^:]+):}, 1]
      calls << { model: model_id, payload: payload }
      step = script.fetch(model_id).shift or raise "no scripted response left for #{model_id}"
      step.is_a?(Class) ? raise(step, "Gemini'ye ulaşılamadı (ReadTimeout)") : step
    end
    Llm::GeminiClient.send(:private, :request)
    ENV["GEMINI_API_KEY"] = "test-key"
    yield calls
  ensure
    ENV.delete("GEMINI_API_KEY")
    ENV.delete("GEMINI_DECISION_MODELS")
    Llm::GeminiClient.send(:define_method, :request, original)
    Llm::GeminiClient.send(:private, :request)
  end

  test "the client sends JSON Schema first and retries once with the OpenAPI subset when it is rejected" do
    with_gemini("m1" => [ error(400, "INVALID_ARGUMENT", "Unknown name responseJsonSchema"), ok({ answer: "yes" }) ]) do |calls|
      result = Llm::GeminiClient.new(api_key: "k", model: "m1").complete(system: "s", user: "u", schema: SCHEMA)
      assert_equal({ "answer" => "yes" }, result.data)
      assert_equal "gemini", result.source
      first, second = calls.map { |c| c[:payload][:generationConfig] }
      assert first.key?(:responseJsonSchema)
      assert_equal 0, first[:temperature]
      assert_equal "application/json", first[:responseMimeType]
      cleaned = second.fetch(:responseSchema)
      assert_not cleaned.key?("additionalProperties")
      assert_equal "string", cleaned.dig("properties", "answer", "type")
      assert_equal true, cleaned.dig("properties", "answer", "nullable")
    end
  end

  test "429, 5xx, 404 and timeouts fall through the model chain to the next model" do
    ENV["GEMINI_DECISION_MODELS"] = "a,b,c,d,e"
    script = { "a" => [ error(429, "RESOURCE_EXHAUSTED") ], "b" => [ error(503, "UNAVAILABLE") ], "c" => [ error(404, "NOT_FOUND") ],
               "d" => [ Llm::ModelUnavailable ], "e" => [ ok({ answer: "no" }, model: "e") ] }
    with_gemini(script) do |calls|
      ENV["GEMINI_DECISION_MODELS"] = "a,b,c,d,e"
      result = Llm.gemini_complete(kind: :decision, system: "s", user: "u", schema: SCHEMA)
      assert_equal "e", result.model
      assert_equal %w[a b c d e], calls.map { |c| c[:model] }
    end
  end

  test "an exhausted chain raises one readable error; a bad request does not walk the chain" do
    with_gemini("a" => [ error(429, "RESOURCE_EXHAUSTED") ], "b" => [ error(500, "INTERNAL") ]) do
      ENV["GEMINI_DECISION_MODELS"] = "a,b"
      err = assert_raises(Llm::Error) { Llm.gemini_complete(kind: :decision, system: "s", user: "u", schema: SCHEMA) }
      assert_match(/karar zincirindeki hiçbir model yanıt vermedi/, err.message)
      assert_match(/a: .*b: /, err.message)
    end
    with_gemini("a" => [ error(403, "PERMISSION_DENIED", "bad key") ], "b" => []) do |calls|
      ENV["GEMINI_DECISION_MODELS"] = "a,b"
      assert_raises(Llm::Error) { Llm.gemini_complete(kind: :decision, system: "s", user: "u", schema: SCHEMA) }
      assert_equal %w[a], calls.map { |c| c[:model] }
    end
  end

  test "model registry reads the env chains, puts the panel choice first and exposes both chains" do
    ENV["GEMINI_DECISION_MODELS"] = " models/x , y ,, x "
    assert_equal %w[x y], Llm::GeminiModels.decision
    assert_equal %w[z x y], Llm::GeminiModels.decision(preferred: "z")
    ENV.delete("GEMINI_DECISION_MODELS")
    assert_equal Llm::GeminiModels::DEFAULTS[:decision], Llm::GeminiModels.decision
    json = Llm::GeminiModels.as_json
    assert_equal false, json[:configured]
    assert json[:generation].any?
  ensure
    ENV.delete("GEMINI_DECISION_MODELS")
  end

  test "gemini is free by default and priced only when GEMINI_PRICE_* is set" do
    assert_equal 0, AiPricing.cost(tokens_in: 1_000_000, tokens_out: 1_000_000, source: "gemini")
    ENV["GEMINI_PRICE_INPUT_PER_1M"] = "0.10"
    ENV["GEMINI_PRICE_OUTPUT_PER_1M"] = "0.40"
    assert_equal BigDecimal("0.5"), AiPricing.cost(tokens_in: 1_000_000, tokens_out: 1_000_000, source: "gemini")
  ensure
    ENV.delete("GEMINI_PRICE_INPUT_PER_1M")
    ENV.delete("GEMINI_PRICE_OUTPUT_PER_1M")
  end

  test "the old local preference is read as gemini" do
    assert_equal "gemini", User.normalize_ai_preference("local")
    assert_equal "paid", User.normalize_ai_preference("paid")
    assert_equal %w[gemini paid], User::AI_PROVIDER_PREFERENCES
  end
end
