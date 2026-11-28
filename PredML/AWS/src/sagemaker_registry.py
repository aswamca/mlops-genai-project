from __future__ import annotations

import shutil
import tarfile
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

import boto3
import numpy as np
import pandas as pd
import xgboost as xgb

from config import AWS_REGION, SAGEMAKER_MODEL_PACKAGE_GROUP


@dataclass(frozen=True)
class LoadedModel:
    version: str
    model: SageMakerXGBoostModel
    feature_columns: list[str]


class SageMakerXGBoostModel:
    def __init__(self, booster: xgb.Booster) -> None:
        self._booster = booster

    def predict(self, data: pd.DataFrame) -> np.ndarray:
        matrix = xgb.DMatrix(data, feature_names=list(data.columns))
        return self._booster.predict(matrix)


def _approved_package(client: Any, package_group_name: str) -> dict[str, Any]:
    paginator = client.get_paginator("list_model_packages")
    for page in paginator.paginate(
        ModelPackageGroupName=package_group_name,
        ModelApprovalStatus="Approved",
        SortBy="CreationTime",
        SortOrder="Descending",
        PaginationConfig={"PageSize": 100},
    ):
        packages = page.get("ModelPackageSummaryList", [])
        if packages:
            return client.describe_model_package(
                ModelPackageName=packages[0]["ModelPackageArn"]
            )
    raise RuntimeError(
        f"No approved package found in SageMaker Model Package Group "
        f"'{package_group_name}'. Approve a package before starting the API."
    )


def _download_booster(model_data_url: str, region: str) -> xgb.Booster:
    parsed_uri = urlparse(model_data_url)
    if parsed_uri.scheme != "s3" or not parsed_uri.netloc or not parsed_uri.path.strip("/"):
        raise RuntimeError(
            f"SageMaker model package has an invalid S3 ModelDataUrl: {model_data_url!r}"
        )

    bucket = parsed_uri.netloc
    key = parsed_uri.path.lstrip("/")
    s3 = boto3.client("s3", region_name=region)
    with tempfile.TemporaryDirectory() as temp_dir:
        archive_path = Path(temp_dir) / "model.tar.gz"
        model_path = Path(temp_dir) / "xgboost-model"
        s3.download_file(bucket, key, str(archive_path))

        with tarfile.open(archive_path, mode="r:gz") as archive:
            members = [
                member
                for member in archive.getmembers()
                if Path(member.name).name == "xgboost-model" and member.isfile()
            ]
            if len(members) != 1:
                raise RuntimeError(
                    "SageMaker model archive must contain exactly one xgboost-model file."
                )
            source = archive.extractfile(members[0])
            if source is None:
                raise RuntimeError("Could not read the XGBoost model from the package archive.")
            with source, model_path.open("wb") as destination:
                shutil.copyfileobj(source, destination)

        booster = xgb.Booster()
        booster.load_model(str(model_path))
        return booster


def load_approved_model(
    package_group_name: str = SAGEMAKER_MODEL_PACKAGE_GROUP,
    region: str = AWS_REGION,
) -> LoadedModel:
    client = boto3.client("sagemaker", region_name=region)
    package = _approved_package(client, package_group_name)
    containers = package.get("InferenceSpecification", {}).get("Containers", [])
    if not containers or not containers[0].get("ModelDataUrl"):
        raise RuntimeError(
            f"Approved SageMaker model package {package.get('ModelPackageArn')} "
            "does not contain a model artifact."
        )

    metadata = package.get("CustomerMetadataProperties", {})
    feature_columns_raw = metadata.get("feature_columns", "")
    feature_columns = feature_columns_raw.split()
    if not feature_columns:
        raise RuntimeError(
            f"Approved SageMaker model package {package.get('ModelPackageArn')} "
            "has no feature_columns metadata."
        )

    package_version = package.get("ModelPackageVersion")
    if package_version is None:
        raise RuntimeError(
            f"Approved SageMaker model package {package.get('ModelPackageArn')} "
            "has no package version."
        )

    booster = _download_booster(containers[0]["ModelDataUrl"], region)
    return LoadedModel(
        version=str(package_version),
        model=SageMakerXGBoostModel(booster),
        feature_columns=feature_columns,
    )
