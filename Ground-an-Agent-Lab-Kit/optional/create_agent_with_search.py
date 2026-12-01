"""
Ground an Agent lab – OPTIONAL code path for developers (Exercise 4 in code).
Creates a prompt agent with the Azure AI Search tool, asks a question, prints citations.
Based on the Microsoft Learn sample "Connect an Azure AI Search index to Foundry agents".

    pip install "azure-ai-projects>=2.0.0" azure-identity
    az login
    set FOUNDRY_PROJECT_ENDPOINT=https://<resource>.services.ai.azure.com/api/projects/<project>
    set MODEL_DEPLOYMENT=<your chat model deployment name>
    set SEARCH_CONNECTION=<project connection name to your search service>
    set SEARCH_INDEX=<your index name, e.g. hr-docs-ab-index>
    python create_agent_with_search.py
"""
import os
from azure.identity import DefaultAzureCredential
from azure.ai.projects import AIProjectClient
from azure.ai.projects.models import (
    AzureAISearchTool, PromptAgentDefinition, AzureAISearchToolResource,
    AISearchIndexResource, AzureAISearchQueryType,
)

ENDPOINT = os.environ["FOUNDRY_PROJECT_ENDPOINT"]
MODEL = os.environ["MODEL_DEPLOYMENT"]
CONN = os.environ["SEARCH_CONNECTION"]
INDEX = os.environ["SEARCH_INDEX"]

INSTRUCTIONS = open(os.path.join(os.path.dirname(__file__), "..", "01_agent-instructions.txt"),
                    encoding="utf-8").read().split("--- VERSION C")[1].split("\n", 1)[1].strip()

with AIProjectClient(endpoint=ENDPOINT, credential=DefaultAzureCredential()) as project:
    conn_id = project.connections.get(CONN).id
    agent = project.agents.create_version(
        agent_name="hr-assistant-code",
        definition=PromptAgentDefinition(
            model=MODEL,
            instructions=INSTRUCTIONS,
            tools=[AzureAISearchTool(azure_ai_search=AzureAISearchToolResource(indexes=[
                AISearchIndexResource(project_connection_id=conn_id, index_name=INDEX,
                                      query_type=AzureAISearchQueryType.VECTOR_SEMANTIC_HYBRID)
            ]))],
        ),
    )
    print(f"Agent created: {agent.name} v{agent.version}")
    question = input("Question (Enter for demo question): ").strip() or \
        "Does my health plan cover eye exams, and how much can I claim back through PerksPlus?"
    with project.get_openai_client(agent_name=agent.name) as openai:
        resp = openai.responses.create(input=question, tool_choice="required")
        print("\n" + resp.output_text)
        for item in resp.output:
            if getattr(item, "type", "") == "message":
                for c in item.content:
                    for a in getattr(c, "annotations", []) or []:
                        if a.type == "url_citation":
                            print(f"  [citation] {getattr(a, 'title', '')} {a.url}")
    if input("\nDelete the agent? [y/N] ").lower() == "y":
        project.agents.delete_version(agent_name=agent.name, agent_version=agent.version)
