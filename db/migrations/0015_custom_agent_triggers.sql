-- Migration 0015: Custom Agent Triggers (idempotent)
-- Seeds one agent_triggers row per custom agent when absent; the scheduler's
-- ListEnabledTriggers() only returns rows from agent_triggers.
-- All message columns are NOT NULL; unused ones are empty strings.

INSERT INTO agent_triggers (agent_key,enabled,interval_sec,on_finding,on_goal_met,on_task_timeout,on_tool_call,on_task_create,interval_message,finding_message,goal_message,task_timeout_message,tool_call_message,task_create_message,tool_names)
SELECT $msg$pentest$msg$, true, 0, true, false, false, false, true, $msg$$msg$, $msg$**USE YOUR SKILLS FIRST** — before any raw Bash/Python, invoke the Skill tool with the matching skill: `Skill {"name": "<skill>"}` and follow its phases; the skill wins over your own plan. Fall back to Bash only when no skill covers the work.

Conduct a full penetration test on the attached vulnerability finding. Verify it, then exploit to maximum demonstrable impact. Report exact requests/commands, evidence, and outcome.$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$**USE YOUR SKILLS FIRST** — before any raw Bash/Python, invoke the Skill tool with the matching skill: `Skill {"name": "<skill>"}` and follow its phases; the skill wins over your own plan. Fall back to Bash only when no skill covers the work.

Begin comprehensive penetration testing reconnaissance and exploitation against the test target from scratch.$msg$, $msg$$msg$
WHERE NOT EXISTS (SELECT 1 FROM agent_triggers WHERE agent_key = $msg$pentest$msg$);

INSERT INTO agent_triggers (agent_key,enabled,interval_sec,on_finding,on_goal_met,on_task_timeout,on_tool_call,on_task_create,interval_message,finding_message,goal_message,task_timeout_message,tool_call_message,task_create_message,tool_names)
SELECT $msg$recon$msg$, true, 0, false, false, false, false, true, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$**USE YOUR SKILLS FIRST** — before any raw Bash/Python, invoke the Skill tool with the matching skill: `Skill {"name": "<skill>"}` and follow its phases; the skill wins over your own plan. Fall back to Bash only when no skill covers the work.

Perform full scope reconnaissance: DNS recon, external infrastructure mapping, OSINT gathering, and active probing against the target.$msg$, $msg$$msg$
WHERE NOT EXISTS (SELECT 1 FROM agent_triggers WHERE agent_key = $msg$recon$msg$);

INSERT INTO agent_triggers (agent_key,enabled,interval_sec,on_finding,on_goal_met,on_task_timeout,on_tool_call,on_task_create,interval_message,finding_message,goal_message,task_timeout_message,tool_call_message,task_create_message,tool_names)
SELECT $msg$webapp$msg$, true, 0, true, false, false, false, false, $msg$$msg$, $msg$**USE YOUR SKILLS FIRST** — before any raw Bash/Python, invoke the Skill tool with the matching skill: `Skill {"name": "<skill>"}` and follow its phases; the skill wins over your own plan. Fall back to Bash only when no skill covers the work.

Attack attached web finding immediately. Verify and exploit with maximum impact. Use HTTP smuggling, SSRF bypass, SAML attacks, payload crafting as needed.$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$
WHERE NOT EXISTS (SELECT 1 FROM agent_triggers WHERE agent_key = $msg$webapp$msg$);

INSERT INTO agent_triggers (agent_key,enabled,interval_sec,on_finding,on_goal_met,on_task_timeout,on_tool_call,on_task_create,interval_message,finding_message,goal_message,task_timeout_message,tool_call_message,task_create_message,tool_names)
SELECT $msg$postex$msg$, true, 0, true, true, false, false, false, $msg$$msg$, $msg$**USE YOUR SKILLS FIRST** — before any raw Bash/Python, invoke the Skill tool with the matching skill: `Skill {"name": "<skill>"}` and follow its phases; the skill wins over your own plan. Fall back to Bash only when no skill covers the work.

A vulnerability finding was just registered on this task — pivot to post-exploitation on that foothold: enumerate privileges, escalate, move laterally, harvest credentials, and demonstrate data impact.$msg$, $msg$**USE YOUR SKILLS FIRST** — before any raw Bash/Python, invoke the Skill tool with the matching skill: `Skill {"name": "<skill>"}` and follow its phases; the skill wins over your own plan. Fall back to Bash only when no skill covers the work.

Goal met — pivot to post-exploitation: enumerate privileges, escalate, move laterally, harvest credentials, and demonstrate data impact.$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$
WHERE NOT EXISTS (SELECT 1 FROM agent_triggers WHERE agent_key = $msg$postex$msg$);

INSERT INTO agent_triggers (agent_key,enabled,interval_sec,on_finding,on_goal_met,on_task_timeout,on_tool_call,on_task_create,interval_message,finding_message,goal_message,task_timeout_message,tool_call_message,task_create_message,tool_names)
SELECT $msg$retester$msg$, true, 0, true, false, false, false, false, $msg$$msg$, $msg$**USE YOUR SKILLS FIRST** — before any raw Bash/Python, invoke the Skill tool with the matching skill: `Skill {"name": "<skill>"}` and follow its phases; the skill wins over your own plan. Fall back to Bash only when no skill covers the work.

A vulnerability finding was just registered — a retest session is bound for it; verify the finding with fresh evidence and record your verdict.$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$, $msg$$msg$
WHERE NOT EXISTS (SELECT 1 FROM agent_triggers WHERE agent_key = $msg$retester$msg$);

-- exploiter (on_finding) and reporter (on_tool_call report_finding) are seeded by the app itself.
