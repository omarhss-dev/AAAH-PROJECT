"""
Collecteur de contexte CloudWatch — Récupère logs et métriques
pour nourrir le diagnostic RCA de Claude 3.
"""
import boto3
import logging
from datetime import datetime, timedelta, timezone
from agent.config import AWS_REGION, PROJECT_NAME, ENVIRONMENT

logger = logging.getLogger(__name__)


class CloudWatchCollector:
    def __init__(self, region: str = AWS_REGION):
        self.cw_logs = boto3.client("logs", region_name=region)
        self.cw_metrics = boto3.client("cloudwatch", region_name=region)
        self.ec2 = boto3.client("ec2", region_name=region)

    # ─────────────────────────────────────
    # LOGS — Derniers événements de l'app
    # ─────────────────────────────────────
    def get_recent_app_logs(
        self,
        instance_id: str | None = None,
        minutes: int = 10,
        limit: int = 50
    ) -> list[str]:
        """
        Récupère les derniers logs de l'application AAAH
        depuis le log group CloudWatch.
        """
        log_group = f"/aaah/{ENVIRONMENT}/app"
        logs = []

        try:
            # Lister les streams (filtrer par instance si fourni)
            streams = self.cw_logs.describe_log_streams(
                logGroupName=log_group,
                orderBy="LastEventTime",
                descending=True,
                limit=10
            ).get("logStreams", [])

            for stream in streams:
                stream_name = stream["logStreamName"]
                
                # Filtrer par instance_id si demandé
                if instance_id and instance_id not in stream_name:
                    continue

                # Récupérer les événements récents
                events = self.cw_logs.get_log_events(
                    logGroupName=log_group,
                    logStreamName=stream_name,
                    startTime=int(
                        (datetime.now(timezone.utc) - timedelta(minutes=minutes))
                        .timestamp() * 1000
                    ),
                    limit=limit
                ).get("events", [])

                for event in events:
                    timestamp = datetime.fromtimestamp(
                        event["timestamp"] / 1000, tz=timezone.utc
                    ).isoformat()
                    logs.append(f"[{timestamp}] {event['message'].strip()}")

                if len(logs) >= limit:
                    break

            logger.info(f"Collected {len(logs)} app log lines")
            return logs[:limit]

        except Exception as e:
            logger.warning(f"Could not fetch app logs: {e}")
            return [f"[WARN] Log collection failed: {str(e)}"]

    # ─────────────────────────────────────
    # MÉTRIQUES — Snapshot pour le diagnostic
    # ─────────────────────────────────────
    def get_cpu_metrics(
        self,
        asg_name: str,
        minutes: int = 15
    ) -> list[dict]:
        """
        Récupère l'historique CPU de l'ASG sur les N dernières minutes.
        """
        end_time = datetime.now(timezone.utc)
        start_time = end_time - timedelta(minutes=minutes)

        try:
            response = self.cw_metrics.get_metric_statistics(
                Namespace="AWS/EC2",
                MetricName="CPUUtilization",
                Dimensions=[{"Name": "AutoScalingGroupName", "Value": asg_name}],
                StartTime=start_time,
                EndTime=end_time,
                Period=60,
                Statistics=["Average", "Maximum"]
            )
            
            metrics = []
            for point in response.get("Datapoints", []):
                metrics.append({
                    "timestamp": point["Timestamp"].isoformat(),
                    "average_cpu": round(point["Average"], 2),
                    "max_cpu": round(point["Maximum"], 2)
                })
            
            # Trier par timestamp chronologique
            metrics.sort(key=lambda x: x["timestamp"])
            logger.info(f"Collected {len(metrics)} CPU data points")
            return metrics

        except Exception as e:
            logger.warning(f"Could not fetch CPU metrics: {e}")
            return []

    def get_error_rate_metrics(
        self,
        alb_arn_suffix: str,
        minutes: int = 15
    ) -> dict:
        """
        Récupère les métriques 5xx et RequestCount de l'ALB.
        """
        end_time = datetime.now(timezone.utc)
        start_time = end_time - timedelta(minutes=minutes)
        dimensions = [{"Name": "LoadBalancer", "Value": alb_arn_suffix}]

        result = {"5xx_count": 0, "total_requests": 0, "error_rate": 0.0}

        try:
            # 5xx
            resp_5xx = self.cw_metrics.get_metric_statistics(
                Namespace="AWS/ApplicationELB",
                MetricName="HTTPCode_Target_5XX_Count",
                Dimensions=dimensions,
                StartTime=start_time,
                EndTime=end_time,
                Period=60,
                Statistics=["Sum"]
            )
            result["5xx_count"] = sum(
                p["Sum"] for p in resp_5xx.get("Datapoints", [])
            )

            # Total requests
            resp_req = self.cw_metrics.get_metric_statistics(
                Namespace="AWS/ApplicationELB",
                MetricName="RequestCount",
                Dimensions=dimensions,
                StartTime=start_time,
                EndTime=end_time,
                Period=60,
                Statistics=["Sum"]
            )
            result["total_requests"] = sum(
                p["Sum"] for p in resp_req.get("Datapoints", [])
            )

            if result["total_requests"] > 0:
                result["error_rate"] = round(
                    (result["5xx_count"] / result["total_requests"]) * 100, 2
                )

            logger.info(f"ALB metrics: {result}")
            return result

        except Exception as e:
            logger.warning(f"Could not fetch ALB metrics: {e}")
            return result

    def get_unhealthy_host_count(
        self,
        alb_arn_suffix: str,
        tg_arn_suffix: str,
        minutes: int = 10
    ) -> list[dict]:
        """
        Récupère l'historique des hosts unhealthy.
        """
        end_time = datetime.now(timezone.utc)
        start_time = end_time - timedelta(minutes=minutes)

        try:
            response = self.cw_metrics.get_metric_statistics(
                Namespace="AWS/ApplicationELB",
                MetricName="UnHealthyHostCount",
                Dimensions=[
                    {"Name": "LoadBalancer", "Value": alb_arn_suffix},
                    {"Name": "TargetGroup", "Value": tg_arn_suffix}
                ],
                StartTime=start_time,
                EndTime=end_time,
                Period=60,
                Statistics=["Average"]
            )

            data = []
            for point in response.get("Datapoints", []):
                data.append({
                    "timestamp": point["Timestamp"].isoformat(),
                    "unhealthy_hosts": point["Average"]
                })
            data.sort(key=lambda x: x["timestamp"])
            return data

        except Exception as e:
            logger.warning(f"Could not fetch unhealthy host count: {e}")
            return []

    # ─────────────────────────────────────
    # INSTANCES — Metadata EC2
    # ─────────────────────────────────────
    def get_asg_instances(self, asg_name: str) -> list[dict]:
        """
        Liste les instances de l'ASG avec leur statut.
        """
        try:
            # Trouver les instances par tag
            response = self.ec2.describe_instances(
                Filters=[
                    {"Name": "tag:aws:autoscaling:groupName", "Values": [asg_name]},
                    {"Name": "instance-state-name", "Values": ["pending", "running", "stopping", "stopped"]}
                ]
            )

            instances = []
            for reservation in response.get("Reservations", []):
                for inst in reservation.get("Instances", []):
                    instances.append({
                        "instance_id": inst["InstanceId"],
                        "state": inst["State"]["Name"],
                        "type": inst["InstanceType"],
                        "private_ip": inst.get("PrivateIpAddress", "N/A"),
                        "public_ip": inst.get("PublicIpAddress", "N/A"),
                        "launch_time": inst["LaunchTime"].isoformat()
                    })

            logger.info(f"Found {len(instances)} instances in ASG {asg_name}")
            return instances

        except Exception as e:
            logger.error(f"Could not list ASG instances: {e}")
            return []

    # ─────────────────────────────────────
    # ASSEMBLAGE — Contexte complet
    # ─────────────────────────────────────
    def build_context(
        self,
        incident: dict,
        alb_arn_suffix: str | None = None,
        tg_arn_suffix: str | None = None
    ) -> dict:
        """
        Assemble le contexte complet pour le diagnostic IA
        en fonction du type d'incident.
        """
        action_type = incident.get("action_type", "unknown")
        asg_name = incident.get("resource_id", "")
        
        context = {
            "incident": incident,
            "collected_at": datetime.now(timezone.utc).isoformat(),
            "instances": self.get_asg_instances(asg_name),
            "app_logs": [],
            "cpu_metrics": [],
            "alb_metrics": {},
            "unhealthy_history": []
        }

        # Logs applicatifs (utile pour tous les cas)
        context["app_logs"] = self.get_recent_app_logs(minutes=10, limit=30)

        # CPU (utile pour scale-out)
        if action_type == "scale-out":
            context["cpu_metrics"] = self.get_cpu_metrics(asg_name, minutes=15)

        # ALB metrics (utile pour service-down et error-rate)
        if alb_arn_suffix:
            if action_type == "rollback":
                context["alb_metrics"] = self.get_error_rate_metrics(
                    alb_arn_suffix, minutes=15
                )
            if action_type in ("restart-ssm", "rollback"):
                context["unhealthy_history"] = self.get_unhealthy_host_count(
                    alb_arn_suffix, tg_arn_suffix, minutes=10
                )

        return context