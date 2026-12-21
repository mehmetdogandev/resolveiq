# Estimated cost per call. Prices (USD per 1M tokens) come from server-side env
# so they can be updated without a deploy; defaults are OpenAI's published
# gpt-4o-mini list prices. Real billing may differ, so the UI labels it "estimated".
module AiPricing
  module_function

  def input_per_million
    BigDecimal(ENV.fetch("OPENAI_PRICE_INPUT_PER_1M", "0.15"))
  end

  def output_per_million
    BigDecimal(ENV.fetch("OPENAI_PRICE_OUTPUT_PER_1M", "0.60"))
  end

  # Gemini's free tier costs nothing; set GEMINI_PRICE_* when the key is on a paid plan.
  def gemini_input_per_million
    BigDecimal(ENV.fetch("GEMINI_PRICE_INPUT_PER_1M", "0"))
  end

  def gemini_output_per_million
    BigDecimal(ENV.fetch("GEMINI_PRICE_OUTPUT_PER_1M", "0"))
  end

  def cost(tokens_in:, tokens_out:, source:)
    input, output =
      case source.to_s
      when "openai" then [ input_per_million, output_per_million ]
      when "gemini" then [ gemini_input_per_million, gemini_output_per_million ]
      else return BigDecimal("0")
      end

    ((tokens_in.to_i * input) + (tokens_out.to_i * output)) / 1_000_000
  end

  def free_source?(source)
    %w[ollama gemini classifier repeatable fallback fake none].include?(source.to_s)
  end
end

