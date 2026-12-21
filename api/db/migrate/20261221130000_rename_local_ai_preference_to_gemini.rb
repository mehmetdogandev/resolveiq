# The free option is now Google Gemini: users.ai_provider_preference 'local' -> 'gemini'.
# agent_runs.source already allows 'gemini' (see 20261221100000_add_decision_layer).
class RenameLocalAiPreferenceToGemini < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :users, name: "users_ai_provider_preference_check"
    execute "UPDATE users SET ai_provider_preference = 'gemini' WHERE ai_provider_preference = 'local'"
    change_column_default :users, :ai_provider_preference, from: "local", to: "gemini"
    add_check_constraint :users, "ai_provider_preference IN ('gemini','paid')", name: "users_ai_provider_preference_check"
  end

  def down
    remove_check_constraint :users, name: "users_ai_provider_preference_check"
    execute "UPDATE users SET ai_provider_preference = 'local' WHERE ai_provider_preference = 'gemini'"
    change_column_default :users, :ai_provider_preference, from: "gemini", to: "local"
    add_check_constraint :users, "ai_provider_preference IN ('local','paid')", name: "users_ai_provider_preference_check"
  end
end
