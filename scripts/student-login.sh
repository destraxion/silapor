#!/bin/bash
# SiLapor! Student IAM Login
# Logs into the AWS CLI as the student IAM user for a participant,
# so verification (verify.sh) can run without manual credential switching.
#
# Usage:
#   ./student-login.sh <N>                 # N = participant desk number (e.g. 01)
#   ./student-login.sh <N> --profile silapor-student-01
#   ./student-login.sh <N> --role-arn arn:aws:iam::ACCOUNT:role/LabRole
#
# Region is locked to us-east-1. Confirms identity via sts:GetCallerIdentity.
# Exports AWS_DEFAULT_REGION, AWS_PROFILE (when a profile is used),
# SILAPOR_PARTICIPANT, SILAPOR_S3_BUCKET.
set -uo pipefail

REGION="us-east-1"
export AWS_DEFAULT_REGION="$REGION"

usage() {
    echo "Usage: $0 <N> [--profile <name>] [--role-arn <arn>]"
    echo "  <N>        Participant desk number (e.g. 01)"
    echo "  --profile  AWS CLI named profile to use (default: silapor-student-<N>)"
    echo "  --role-arn Optional role ARN to assume after login"
    echo ""
    echo "Example: $0 01 --profile silapor-student-01"
    exit 1
}

if [ "$#" -lt 1 ]; then
    usage
fi

N="$1"
shift || true

PROFILE="silapor-student-${N}"
ROLE_ARN=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --profile)
            shift
            PROFILE="$1"
            shift
            ;;
        --role-arn)
            shift
            ROLE_ARN="$1"
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "Unknown option: $1"
            usage
            ;;
    esac
done

SILAPOR_PARTICIPANT="LKS-${N}"
# S3 bucket follows new spec: silapor-media-<ACCOUNT_ID> (discovered after STS call)
SILAPOR_S3_BUCKET=""

echo "=============================================="
echo " SiLapor! Student IAM Login — LKS-${N}"
echo " Region: ${REGION}"
echo " Profile: ${PROFILE}"
echo "=============================================="

# Verify AWS CLI is available
if ! command -v aws >/dev/null 2>&1; then
    echo "[ERROR] AWS CLI not found. Install it first: https://aws.amazon.com/cli/"
    exit 1
fi

# If a role ARN is supplied, assume it and set temporary credentials.
if [ -n "$ROLE_ARN" ]; then
    echo "[INFO] Assuming role: ${ROLE_ARN}"
    CREDS=$(aws sts assume-role \
        --role-arn "$ROLE_ARN" \
        --role-session-name "silapor-student-${N}-$(date +%s)" \
        --profile "$PROFILE" \
        --output json 2>/dev/null) || {
        echo "[ERROR] Failed to assume role ${ROLE_ARN} with profile ${PROFILE}"
        exit 1
    }
    export AWS_ACCESS_KEY_ID=$(echo "$CREDS" | jq -r '.Credentials.AccessKeyId')
    export AWS_SECRET_ACCESS_KEY=$(echo "$CREDS" | jq -r '.Credentials.SecretAccessKey')
    export AWS_SESSION_TOKEN=$(echo "$CREDS" | jq -r '.Credentials.SessionToken')
    unset AWS_PROFILE
    echo "[OK] Assumed role with temporary credentials"
else
    export AWS_PROFILE="$PROFILE"
    echo "[INFO] Using AWS CLI profile: ${PROFILE}"
fi

# Confirm identity
echo "[INFO] Verifying identity with sts:GetCallerIdentity ..."
IDENTITY=$(aws sts get-caller-identity --output json 2>/dev/null) || {
    echo "[ERROR] sts:GetCallerIdentity failed. Check your credentials/profile."
    echo "        Tip: run 'aws configure --profile ${PROFILE}' or 'aws sso login' first."
    exit 1
}

ACCOUNT=$(echo "$IDENTITY" | jq -r '.Account')
USER_ARN=$(echo "$IDENTITY" | jq -r '.Arn')
USER_ID=$(echo "$IDENTITY" | jq -r '.UserId')

echo "[OK] Logged in as:"
echo "       Account : ${ACCOUNT}"
echo "       User/Role: ${USER_ARN}"
echo "       UserId  : ${USER_ID}"

# Export participant-level variables for verify.sh / downstream use
export SILAPOR_PARTICIPANT="LKS-${N}"
export SILAPOR_S3_BUCKET="silapor-media-${ACCOUNT}"

echo ""
echo "=============================================="
echo " Login complete — ready to verify LKS-${N}"
echo " Run: ./verify.sh ${N}"
echo "=============================================="
