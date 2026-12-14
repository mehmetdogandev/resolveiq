class AddAiGuardAndProviderPreference < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :ai_provider_preference, :string, null: false, default: "local"
    add_check_constraint :users,
                         "ai_provider_preference IN ('local','paid')",
                         name: "users_ai_provider_preference_check"

    add_column :agent_runs, :execution_tier, :string
    add_column :agent_runs, :decision_reason, :text
    add_column :agent_runs, :can_execute, :boolean, null: false, default: true
    add_column :agent_runs, :needs_human_reasons, :jsonb, null: false, default: []
    add_column :agent_runs, :guard_status, :string, null: false, default: "passed"
    add_column :agent_runs, :guard_matches, :jsonb, null: false, default: []

    remove_check_constraint :agent_runs, name: "agent_runs_status_check"
    add_check_constraint :agent_runs,
                         "status IN ('succeeded','failed','blocked_injection','needs_human')",
                         name: "agent_runs_status_check"

    remove_check_constraint :agent_runs, name: "agent_runs_source_check"
    add_check_constraint :agent_runs,
                         "source IN ('openai','ollama','repeatable','fallback','fake','none')",
                         name: "agent_runs_source_check"

    add_check_constraint :agent_runs,
                         "execution_tier IS NULL OR execution_tier IN ('repeatable','light_generative','deep_generative','needs_human','blocked_injection')",
                         name: "agent_runs_execution_tier_check"
    add_check_constraint :agent_runs,
                         "guard_status IN ('passed','blocked','skipped')",
                         name: "agent_runs_guard_status_check"
  end

  def down
    remove_check_constraint :agent_runs, name: "agent_runs_guard_status_check"
    remove_check_constraint :agent_runs, name: "agent_runs_execution_tier_check"

    remove_check_constraint :agent_runs, name: "agent_runs_source_check"
    add_check_constraint :agent_runs,
                         "source IN ('openai','fallback','fake','none')",
                         name: "agent_runs_source_check"

    remove_check_constraint :agent_runs, name: "agent_runs_status_check"
    add_check_constraint :agent_runs,
                         "status IN ('succeeded','failed')",
                         name: "agent_runs_status_check"

    remove_column :agent_runs, :guard_matches
    remove_column :agent_runs, :guard_status
    remove_column :agent_runs, :needs_human_reasons
    remove_column :agent_runs, :can_execute
    remove_column :agent_runs, :decision_reason
    remove_column :agent_runs, :execution_tier

    remove_check_constraint :users, name: "users_ai_provider_preference_check"
    remove_column :users, :ai_provider_preference
  end
end
