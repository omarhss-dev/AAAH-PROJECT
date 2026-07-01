"""
Client Bedrock — Appel Claude 3 pour le diagnostic RCA
Utilise l'API native Bedrock (pas LangChain pour le PoC — moins de dépendances).
"""
import json
import logging
import boto3
from botocore.exceptions import ClientError
from agent.config import BEDROCK_MODEL_ID, BEDROCK_MAX_TOKENS, AWS_REGION
from agent.ai.prompts import SYSTEM_PROMPT, build_diagnostic_prompt

logger = logging.getLogger(__name__)


class BedrockClient:
    def __init__(
        self,
        model_id: str = BEDROCK_MODEL_ID,
        max_tokens: int = BEDROCK_MAX_TOKENS,
        region: str = AWS_REGION
    ):
        self.model_id = model_id
        self.max_tokens = max_tokens
        self.client = boto3.client(
            service_name="bedrock-runtime",
            region_name=region
        )

    def analyze_incident(
        self,
        incident: dict,
        context: dict
    ) -> dict:
        """
        Appelle Claude 3 pour analyser l'incident et retourne
        le diagnostic structuré.

        Returns:
            dict: Diagnostic avec clés:
                - root_cause_category: str
                - recommended_action: str
                - confidence: float
                - reasoning: str
                - key_evidence: list[str]
                - affected_instances: list[str]
                - raw_response: str (pour debug)
        """
        user_prompt = build_diagnostic_prompt(incident, context)

        logger.info(f"Calling Bedrock ({self.model_id})...")
        logger.debug(f"User prompt length: {len(user_prompt)} chars")

        try:
            response = self.client.invoke_model(
                modelId=self.model_id,
                contentType="application/json",
                accept="application/json",
                body=json.dumps({
                    "anthropic_version": "bedrock-2023-05-31",
                    "max_tokens": self.max_tokens,
                    "system": SYSTEM_PROMPT,
                    "messages": [
                        {"role": "user", "content": user_prompt}
                    ]
                })
            )

            # Parser la réponse
            response_body = json.loads(response["body"].read())
            raw_text = response_body["content"][0]["text"]

            logger.info(f"Bedrock raw response: {raw_text[:500]}")

            # Extraire le JSON de la réponse
            diagnostic = self._parse_response(raw_text)
            diagnostic["raw_response"] = raw_text

            logger.info(
                f"Diagnostic: category={diagnostic['root_cause_category']}, "
                f"action={diagnostic['recommended_action']}, "
                f"confidence={diagnostic['confidence']}"
            )

            return diagnostic

        except ClientError as e:
            logger.error(f"Bedrock API error: {e}")
            return {
                "root_cause_category": "unknown",
                "recommended_action": "no_action",
                "confidence": 0.0,
                "reasoning": f"Bedrock API error: {str(e)}",
                "key_evidence": [],
                "affected_instances": [],
                "raw_response": "",
                "error": True
            }
        except Exception as e:
            logger.error(f"Unexpected error calling Bedrock: {e}")
            return {
                "root_cause_category": "unknown",
                "recommended_action": "no_action",
                "confidence": 0.0,
                "reasoning": f"Unexpected error: {str(e)}",
                "key_evidence": [],
                "affected_instances": [],
                "raw_response": "",
                "error": True
            }

    def _parse_response(self, raw_text: str) -> dict:
        """
        Parse la réponse Claude 3 pour extraire le JSON.
        Gère les cas où le modèle ajoute du markdown autour du JSON.
        """
        # Tentative 1: JSON direct
        try:
            return json.loads(raw_text)
        except json.JSONDecodeError:
            pass

        # Tentative 2: Extraire JSON depuis du markdown ```json ... ```
        if "```json" in raw_text:
            start = raw_text.index("```json") + 7
            end = raw_text.index("```", start)
            try:
                return json.loads(raw_text[start:end].strip())
            except (json.JSONDecodeError, ValueError):
                pass

        # Tentative 3: Trouver le premier { et dernier }
        if "{" in raw_text and "}" in raw_text:
            start = raw_text.index("{")
            end = raw_text.rindex("}") + 1
            try:
                return json.loads(raw_text[start:end])
            except json.JSONDecodeError:
                pass

        # Échec du parsing
        logger.error(f"Failed to parse Bedrock response as JSON: {raw_text[:200]}")
        return {
            "root_cause_category": "unknown",
            "recommended_action": "no_action",
            "confidence": 0.0,
            "reasoning": f"Failed to parse AI response as JSON. Raw: {raw_text[:200]}",
            "key_evidence": [],
            "affected_instances": [],
            "parse_error": True
        }