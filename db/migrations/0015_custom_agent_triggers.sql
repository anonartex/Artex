-- Migration 0015: Custom Agent Triggers
-- Enable pentest, recon, webapp, postex, retester custom agents via trigger rows
--
-- Background:
-- Custom agents have trigger_* config columns in the agents table for behavior
-- (trigger_run_mode, trigger_merge_mode, trigger_max_parallel), but those do NOT
-- create triggers automatically. The scheduler's ListEnabledTriggers() only returns
-- rows from agent_triggers.
--
-- Without rows in agent_triggers, custom agents never fire even when events occur.
--
-- This migration seeds the initial trigger configuration for the built-in custom
-- agents. Future migrations can add more triggers as needed.

-- Note: All message columns must be non-empty strings due to column constraints

-- pentest agent: full penetration testing on findings AND task creation
INSERT INTO agent_triggers (agent_key, enabled, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
VALUES ('pentest', true, 0, true, false, false, false, true,
    '',
    'Conduct a full penetration test on the attached vulnerability finding. Verify it, then exploit to maximum demonstrable impact. Report exact requests/commands, evidence, and outcome.',
    '', '', '',
    'Begin comprehensive penetration testing reconnaissance and exploitation against the test target from scratch.',
    '')
ON CONFLICT (agent_key, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
DO NOTHING;

-- recon agent: comprehensive recon on task creation only
INSERT INTO agent_triggers (agent_key, enabled, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
VALUES ('recon', true, 0, false, false, false, false, true,
    '', '', '', '', '',
    'Perform full scope reconnaissance: DNS recon, external infrastructure mapping, OSINT gathering, and active probing against the target.',
    '')
ON CONFLICT (agent_key, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
DO NOTHING;

-- webapp agent: web-specific exploits on findings only
INSERT INTO agent_triggers (agent_key, enabled, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
VALUES ('webapp', true, 0, true, false, false, false, false,
    '',
    'Attack the attached web vulnerability finding immediately. Verify and exploit with maximum impact. Use HTTP smuggling, SSRF bypass, SAML attacks, payload crafting as needed.',
    '', '', '', '')
ON CONFLICT (agent_key, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
DO NOTHING;

-- postex agent: post-exploitation on goals met only
INSERT INTO agent_triggers (agent_key, enabled, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
VALUES ('postex', true, 0, false, true, false, false, false,
    '', '',
    'Goal met - pivot to post-exploitation: enumerate privileges, escalate, move laterally, harvest credentials, and demonstrate data impact.',
    '', '', '', '')
ON CONFLICT (agent_key, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
DO NOTHING;

-- retester agent: re-validation on tool_calls only
INSERT INTO agent_triggers (agent_key, enabled, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
VALUES ('retester', true, 0, false, false, false, true, false,
    '', '', '', '',
    'Re-validate the vulnerability with fresh evidence. Re-run exploitation steps and confirm reproducibility. Mark definitively as reproducible or not.'
    , '', '')
ON CONFLICT (agent_key, interval_sec, on_finding, on_goal_met, on_task_timeout, on_tool_call, on_task_create, interval_message, finding_message, goal_message, task_timeout_message, tool_call_message, task_create_message, tool_names)
DO NOTHING;

-- Existing triggers (for reference, not created here):
-- exploiter: Already configured with on_finding=true for immediate exploitation
-- reporter: Already configured with on_tool_call=true for report_finding handling

-- Verification query:
-- SELECT agent_key, enabled, on_finding, on_goal_met, on_task_timeout,
--        on_tool_call, on_task_create
-- FROM agent_triggers
-- WHERE agent_key IN ('pentest', 'recon', 'webapp', 'postex', 'retester',
--                     'exploiter', 'reporter')
-- ORDER BY agent_key;
