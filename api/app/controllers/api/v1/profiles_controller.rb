module Api
  module V1
    class ProfilesController < BaseController
      def update
        pref = User.normalize_ai_preference(params.require(:ai_provider_preference))
        unless User::AI_PROVIDER_PREFERENCES.include?(pref)
          return render_error("ai_provider_preference gemini veya paid olmalı", status: :unprocessable_content, code: "validation_failed")
        end

        if pref == "paid" && ENV["OPENAI_API_KEY"].blank? && !Rails.env.test?
          return render_error(
            "Ücretli modele geçmek için sunucuda OPENAI_API_KEY tanımlı olmalı.",
            status: :unprocessable_content,
            code: "paid_unavailable"
          )
        end

        current_user.update!(ai_provider_preference: pref)
        audit!("user.ai_preference_updated", current_user, ai_provider_preference: pref)
        render json: { user: current_user.me_json }
      end
    end
  end
end
