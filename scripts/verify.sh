#!/bin/bash
# SiLapor! AWS CLI Verification Script — NEW SPEC (docs/soal-peserta.md)
# Usage: ./verify.sh <N>     (N = participant desk number, e.g. 01)
# Region: us-east-1 | Max instance t3.large | RDS Single-AZ | Max t3.large
# Rubric: A:20 B:10 C:15 D:20 E:20 F:10 Tags:5 = 100
# Module maxes are fixed; each check awards its rubric points on PASS.
# Prints per-item PASS/FAIL with remediation hints + per-module subtotal + total.
set -uo pipefail

REGION="us-east-1"
export AWS_DEFAULT_REGION="$REGION"

if [ "$#" -ne 1 ]; then
    echo "Usage: $0 <N>"
    echo "Example: $0 01"
    exit 1
fi

N="$1"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text 2>/dev/null || echo "UNKNOWN")
BUCKET="silapor-media-${ACCOUNT_ID}"

declare -A E MAX_OF
MAX_OF=([A]=20 [B]=10 [C]=15 [D]=20 [E]=20 [F]=10 [Tags]=5)
for m in A B C D E F Tags; do E[$m]=0; done

pass() { # mod pts desc
    E[$1]=$(( ${E[$1]:-0} + $2 ))
    printf '  [PASS] %s (+%d)\n' "$3" "$2"
}
fail() { # mod pts desc [hint]
    printf '  [FAIL] %s (+0/%d)\n' "$3" "$2"
    [ -n "${4:-}" ] && printf '         Hint: %s\n' "$4"
}
hdr() { echo ""; echo "--- MODUL $1: $2 (${MAX_OF[$1]} pts) ---"; }
subtotal() {
    echo "  >> Modul $1: ${E[$1]}/${MAX_OF[$1]}"
}

# Tags check: Project=SiLapor & Env=Prod on 6 resources (5 pts total, partial by count)
check_tags() {
    local resources=("$1" "$2" "$3" "$4" "$5" "$6")
    local p=0 r
    for r in "${resources[@]}"; do
        [ -z "$r" ] || [ "$r" = "None" ] && continue
        local t
        t=$(aws ec2 describe-tags --filters "Name=resource-id,Values=$r" \
            --query 'Tags[?Key==`Project` || Key==`Env`].{Key:Key,Value:Value}' --output json 2>/dev/null || echo "[]")
        local pj ej
        pj=$(echo "$t" | jq -r 'any(.Key=="Project" and .Value=="SiLapor")' 2>/dev/null || echo false)
        ej=$(echo "$t" | jq -r 'any(.Key=="Env" and .Value=="Prod")' 2>/dev/null || echo false)
        [ "$pj" = "true" ] && [ "$ej" = "true" ] && p=$((p+1))
    done
    if [ "$p" -ge 6 ]; then
        E[Tags]=5; echo "  [PASS] Project=SiLapor & Env=Prod on all 6 resources (+5)"
    else
        E[Tags]=$(( p * 5 / 6 ))
        echo "  [FAIL] Tags on ${p}/6 resources (+${E[Tags]}/5)"
        echo "         Hint: add tags Project=SiLapor, Env=Prod to: VPC, ALB, ASG, RDS, ECS Cluster, Lambda"
    fi
}

echo "=============================================="
echo " SiLapor! Verification — Participant LKS-${N}"
echo " Region: ${REGION} | Account: ${ACCOUNT_ID} | Bucket: ${BUCKET}"
echo "=============================================="

# ============================================================
# MODUL A — Jaringan VPC (20 pts)
# ============================================================
hdr A "Jaringan VPC & Subnet"

VPC_ID=$(aws ec2 describe-vpcs --filters "Name=tag:Name,Values=silapor-vpc" --query 'Vpcs[0].VpcId' --output text 2>/dev/null)
if [ -z "$VPC_ID" ] || [ "$VPC_ID" = "None" ]; then
    fail A 4 "VPC silapor-vpc not found" "Create VPC 'silapor-vpc' CIDR 10.50.0.0/16 with DNS hostnames+support enabled"
else
    CIDR=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --query 'Vpcs[0].CidrBlock' --output text)
    DH=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --query 'Vpcs[0].EnableDnsHostnames' --output text)
    DS=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --query 'Vpcs[0].EnableDnsSupport' --output text)
    if [ "$CIDR" = "10.50.0.0/16" ] && [ "$DH" = "True" ] && [ "$DS" = "True" ]; then
        pass A 4 "VPC silapor-vpc 10.50.0.0/16, DNS hostnames+support enabled"
    else
        fail A 4 "VPC CIDR/DNS mismatch (cidr=$CIDR dnsHost=$DH dnsSup=$DS)" "Use CIDR 10.50.0.0/16 and enable DNS hostnames & support"
    fi
fi

E[A]=0
# VPC
if [ -n "${VPC_ID:-}" ] && [ "$VPC_ID" != "None" ]; then
    CIDR=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --query 'Vpcs[0].CidrBlock' --output text)
    DH=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --query 'Vpcs[0].EnableDnsHostnames' --output text)
    DS=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --query 'Vpcs[0].EnableDnsSupport' --output text)
    if [ "$CIDR" = "10.50.0.0/16" ] && [ "$DH" = "True" ] && [ "$DS" = "True" ]; then pass A 4 "VPC silapor-vpc 10.50.0.0/16, DNS hostnames+support on"; else fail A 4 "VPC CIDR/DNS mismatch (cidr=$CIDR dh=$DH ds=$DS)" "Use 10.50.0.0/16 + DNS hostnames/support"; fi
else fail A 4 "VPC silapor-vpc not found" "Create VPC silapor-vpc 10.50.0.0/16 with DNS on"; fi
# public subnets: CIDR/AZ 2 + auto-assign 1
pub_ok=1; auto_ok=1
for spec in "silapor-pub-1:10.50.1.0/24:us-east-1a" "silapor-pub-2:10.50.2.0/24:us-east-1b"; do
    n=${spec%%:*}; rest=${spec#*:}; c=${rest%%:*}; a=${rest##*:}
    sid=$(aws ec2 describe-subnets --filters "Name=tag:Name,Values=$n" --query 'Subnets[0].SubnetId' --output text 2>/dev/null)
    if [ -z "$sid" ] || [ "$sid" = "None" ]; then pub_ok=0; auto_ok=0; continue; fi
    [ "$(aws ec2 describe-subnets --subnet-ids "$sid" --query 'Subnets[0].CidrBlock' --output text)" = "$c" ] || pub_ok=0
    [ "$(aws ec2 describe-subnets --subnet-ids "$sid" --query 'Subnets[0].AvailabilityZone' --output text)" = "$a" ] || pub_ok=0
    [ "$(aws ec2 describe-subnets --subnet-ids "$sid" --query 'Subnets[0].MapPublicIpOnLaunch' --output text)" = "True" ] || auto_ok=0
done
if [ "$pub_ok" = "1" ]; then pass A 2 "Public subnets silapor-pub-1/2 CIDR/AZ correct"; else fail A 2 "Public subnets CIDR/AZ mismatch" "Use 10.50.1.0/24 & 10.50.2.0/24 in us-east-1a/b"; fi
if [ "$auto_ok" = "1" ]; then pass A 1 "Public subnets auto-assign public IP ON"; else fail A 1 "Public subnets missing auto-assign public IP" "Enable auto-assign public IP on silapor-pub-1/2"; fi
# app subnets
app_ok=1
for spec in "silapor-app-1:10.50.11.0/24:us-east-1a" "silapor-app-2:10.50.12.0/24:us-east-1b"; do
    n=${spec%%:*}; rest=${spec#*:}; c=${rest%%:*}; a=${rest##*:}
    sid=$(aws ec2 describe-subnets --filters "Name=tag:Name,Values=$n" --query 'Subnets[0].SubnetId' --output text 2>/dev/null)
    if [ -z "$sid" ] || [ "$sid" = "None" ]; then app_ok=0; continue; fi
    [ "$(aws ec2 describe-subnets --subnet-ids "$sid" --query 'Subnets[0].CidrBlock' --output text)" = "$c" ] || app_ok=0
    [ "$(aws ec2 describe-subnets --subnet-ids "$sid" --query 'Subnets[0].AvailabilityZone' --output text)" = "$a" ] || app_ok=0
done
if [ "$app_ok" = "1" ]; then pass A 3 "App subnets silapor-app-1/2 CIDR/AZ correct"; else fail A 3 "App subnets CIDR/AZ mismatch" "Use 10.50.11.0/24 & 10.50.12.0/24 in us-east-1a/b"; fi
# db subnets
db_ok=1
for spec in "silapor-db-1:10.50.21.0/24:us-east-1a" "silapor-db-2:10.50.22.0/24:us-east-1b"; do
    n=${spec%%:*}; rest=${spec#*:}; c=${rest%%:*}; a=${rest##*:}
    sid=$(aws ec2 describe-subnets --filters "Name=tag:Name,Values=$n" --query 'Subnets[0].SubnetId' --output text 2>/dev/null)
    if [ -z "$sid" ] || [ "$sid" = "None" ]; then db_ok=0; continue; fi
    [ "$(aws ec2 describe-subnets --subnet-ids "$sid" --query 'Subnets[0].CidrBlock' --output text)" = "$c" ] || db_ok=0
    [ "$(aws ec2 describe-subnets --subnet-ids "$sid" --query 'Subnets[0].AvailabilityZone' --output text)" = "$a" ] || db_ok=0
done
if [ "$db_ok" = "1" ]; then pass A 3 "DB subnets silapor-db-1/2 CIDR/AZ correct"; else fail A 3 "DB subnets CIDR/AZ mismatch" "Use 10.50.21.0/24 & 10.50.22.0/24 in us-east-1a/b"; fi

# IGW
IGW_ID=$(aws ec2 describe-internet-gateways --filters "Name=tag:Name,Values=silapor-igw" --query 'InternetGateways[0].InternetGatewayId' --output text 2>/dev/null)
if [ -n "${IGW_ID:-}" ] && [ "$IGW_ID" != "None" ]; then
    att=$(aws ec2 describe-internet-gateways --internet-gateway-ids "$IGW_ID" --query 'InternetGateways[0].Attachments[0].VpcId' --output text)
    if [ "$att" = "$VPC_ID" ]; then pass A 2 "IGW silapor-igw attached to silapor-vpc"; else fail A 2 "IGW not attached to silapor-vpc" "Attach silapor-igw to silapor-vpc"; fi
else fail A 2 "IGW silapor-igw not found" "Create IGW silapor-igw and attach to silapor-vpc"; fi

# NAT
NAT_ID=$(aws ec2 describe-nat-gateways --filter "Name=tag:Name,Values=silapor-nat" --query 'NatGateways[0].NatGatewayId' --output text 2>/dev/null)
if [ -n "${NAT_ID:-}" ] && [ "$NAT_ID" != "None" ]; then
    st=$(aws ec2 describe-nat-gateways --nat-gateway-ids "$NAT_ID" --query 'NatGateways[0].State' --output text)
    nsub=$(aws ec2 describe-nat-gateways --nat-gateway-ids "$NAT_ID" --query 'NatGateways[0].SubnetId' --output text)
    if [ "$st" = "available" ]; then pass A 2 "NAT Gateway silapor-nat available in $nsub"; else fail A 2 "NAT Gateway state $st" "Wait for silapor-nat to become available"; fi
else fail A 2 "NAT Gateway silapor-nat not found" "Create NAT GW silapor-nat in silapor-pub-1 with Elastic IP"; fi

# Route tables
RT_PUB=$(aws ec2 describe-route-tables --filters "Name=tag:Name,Values=silapor-rt-pub" --query 'RouteTables[0].RouteTableId' --output text 2>/dev/null)
RT_PRIV=$(aws ec2 describe-route-tables --filters "Name=tag:Name,Values=silapor-rt-priv" --query 'RouteTables[0].RouteTableId' --output text 2>/dev/null)
if [ -n "${RT_PUB:-}" ] && [ "$RT_PUB" != "None" ]; then
    has_igw=$(aws ec2 describe-route-tables --route-table-ids "$RT_PUB" --query "RouteTables[0].Routes[?GatewayId==\`$IGW_ID\`] | length(@)" --output text 2>/dev/null)
    assoc=$(aws ec2 describe-route-tables --route-table-ids "$RT_PUB" --query 'RouteTables[0].Associations[?SubnetId!=null].SubnetId' --output text 2>/dev/null)
    if [ "${has_igw:-0}" -ge 1 ] && echo "$assoc" | grep -q "silapor-pub"; then pass A 1 "Public RT silapor-rt-pub has IGW route + pub associations"; else fail A 1 "Public RT missing IGW route or pub associations" "Add 0.0.0.0/0->IGW and associate silapor-pub-1/2"; fi
else fail A 1 "Public RT silapor-rt-pub not found" "Create silapor-rt-pub with 0.0.0.0/0->IGW, associate pub-1/2"; fi
if [ -n "${RT_PRIV:-}" ] && [ "$RT_PRIV" != "None" ]; then
    has_nat=$(aws ec2 describe-route-tables --route-table-ids "$RT_PRIV" --query "RouteTables[0].Routes[?NatGatewayId==\`$NAT_ID\`] | length(@)" --output text 2>/dev/null)
    assoc=$(aws ec2 describe-route-tables --route-table-ids "$RT_PRIV" --query 'RouteTables[0].Associations[?SubnetId!=null].SubnetId' --output text 2>/dev/null)
    if [ "${has_nat:-0}" -ge 1 ] && echo "$assoc" | grep -q "silapor-app" && echo "$assoc" | grep -q "silapor-db"; then pass A 1 "Private RT silapor-rt-priv has NAT route + app/db associations"; else fail A 1 "Private RT missing NAT route or app/db associations" "Add 0.0.0.0/0->NAT and associate app-1/2, db-1/2"; fi
else fail A 1 "Private RT silapor-rt-priv not found" "Create silapor-rt-priv with 0.0.0.0/0->NAT, associate app/db subnets"; fi

# NACL
NACL_ID=$(aws ec2 describe-network-acls --filters "Name=tag:Name,Values=silapor-nacl-pub" --query 'NetworkAcls[0].NetworkAclId' --output text 2>/dev/null)
if [ -n "${NACL_ID:-}" ] && [ "$NACL_ID" != "None" ]; then
    assoc=$(aws ec2 describe-network-acls --network-acl-ids "$NACL_ID" --query 'NetworkAcls[0].Associations[?SubnetId!=null].SubnetId' --output text 2>/dev/null)
    inb=$(aws ec2 describe-network-acls --network-acl-ids "$NACL_ID" --query 'NetworkAcls[0].Entries[?Egress==`false`]' --output json 2>/dev/null)
    outb=$(aws ec2 describe-network-acls --network-acl-ids "$NACL_ID" --query 'NetworkAcls[0].Entries[?Egress==`true`]' --output json 2>/dev/null)
    ephem=$(echo "${inb} ${outb}" | jq -s 'add[] | select(.RuleAction=="allow" and .PortRange.From==1024 and .PortRange.To==65535)' 2>/dev/null | jq -s length)
    http80=$(echo "$inb" | jq '[.[] | select(.RuleAction=="allow" and .PortRange.From==80 and .PortRange.To==80)] | length' 2>/dev/null)
    if echo "$assoc" | grep -q "silapor-pub" && [ "${ephem:-0}" -ge 1 ] && [ "${http80:-0}" -ge 1 ]; then pass A 1 "NACL silapor-nacl-pub explicit rules (80/443/ephemeral) on public subnets"; else fail A 1 "NACL missing explicit rules/associations" "Add allow 80/443/ephemeral 1024-65535; associate silapor-pub-1/2"; fi
else fail A 1 "NACL silapor-nacl-pub not found" "Create NACL silapor-nacl-pub with explicit stateless rules on public subnets"; fi

subtotal A

echo ""
# ============================================================
# MODUL B — Security Group Chaining (10 pts)
# ============================================================
hdr B "Keamanan Akses / Security Group Chaining"

declare -A SG=(
    [alb]=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=silapor-sg-alb" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
    [web]=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=silapor-sg-web" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
    [api]=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=silapor-sg-api" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
    [db]=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=silapor-sg-db" --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null)
)
sg_ok=1
for k in alb web api db; do [ -z "${SG[$k]}" ] || [ "${SG[$k]}" = "None" ] && sg_ok=0; done
if [ "$sg_ok" = "1" ]; then pass B 2 "4 SGs exist (silapor-sg-alb/web/api/db)"; else fail B 2 "Missing one or more SGs" "Create silapor-sg-alb/web/api/db in silapor-vpc"; fi
ALB=${SG[alb]:-}; WEB=${SG[web]:-}; API=${SG[api]:-}; DB=${SG[db]:-}

if [ -n "$ALB" ] && [ "$ALB" != "None" ]; then
    n=$(aws ec2 describe-security-groups --group-ids "$ALB" --query 'SecurityGroups[0].IpPermissions[?FromPort==`80` && ToPort==`80`].IpRanges[?CidrIp==`0.0.0.0/0`] | length(@)' --output text 2>/dev/null)
    if [ "${n:-0}" -ge 1 ]; then pass B 1 "silapor-sg-alb allows 0.0.0.0/0:80"; else fail B 1 "silapor-sg-alb missing 0.0.0.0/0:80" "Add inbound HTTP 80 from 0.0.0.0/0"; fi
else fail B 1 "silapor-sg-alb not found" "Create silapor-sg-alb"; fi

sg_chain() { # label sg from_sg port pts
    local label=$1 sg=$2 from=$3 port=$4 pts=$5
    [ -z "$sg" ] || [ "$sg" = "None" ] && { fail B "$pts" "$label: SG missing" "Create $label"; return; }
    [ -z "$from" ] || [ "$from" = "None" ] && { fail B "$pts" "$label: source SG missing" "Ensure source SG exists"; return; }
    local n
    n=$(aws ec2 describe-security-groups --group-ids "$sg" --query "SecurityGroups[0].IpPermissions[?FromPort==\`$port\` && ToPort==\`$port\`].UserIdGroupPairs[?GroupId==\`$from\`] | length(@)" --output text 2>/dev/null)
    if [ "${n:-0}" -ge 1 ]; then pass B "$pts" "$label inbound from source SG on $port"; else fail B "$pts" "$label missing inbound from source SG on $port" "Add inbound $port from source SG (SG reference)"; fi
}
sg_chain "silapor-sg-web" "$WEB" "$ALB" 80 2
sg_chain "silapor-sg-api" "$API" "$ALB" 5000 2
sg_chain "silapor-sg-db" "$DB" "$API" 3306 2

no_world=1
for k in web api db; do
    sg=${SG[$k]:-}
    if [ -z "$sg" ] || [ "$sg" = "None" ]; then no_world=0; continue; fi
    n=$(aws ec2 describe-security-groups --group-ids "$sg" --query 'SecurityGroups[0].IpPermissions[].IpRanges[?CidrIp==`0.0.0.0/0`] | length(@)' --output text 2>/dev/null)
    [ "${n:-0}" -eq 0 ] || no_world=0
done
if [ "$no_world" = "1" ]; then pass B 1 "No 0.0.0.0/0 on web/api/db SGs"; else fail B 1 "Found 0.0.0.0/0 on web/api/db" "Use SG-to-SG references only; remove 0.0.0.0/0"; fi

subtotal B

echo ""
# ============================================================
# MODUL C — Database & Penyimpanan (15 pts)
# ============================================================
hdr C "Database & Penyimpanan"

BSG=$(aws rds describe-db-subnet-groups --db-subnet-group-name silapor-db-subnet --query 'DBSubnetGroups[0].DBSubnetGroupName' --output text 2>/dev/null)
if [ -n "${BSG:-}" ] && [ "$BSG" != "None" ]; then
    subs=$(aws rds describe-db-subnet-groups --db-subnet-group-name silapor-db-subnet --query 'DBSubnetGroups[0].Subnets[].SubnetIdentifier' --output text 2>/dev/null)
    if echo "$subs" | grep -q "silapor-db-1" && echo "$subs" | grep -q "silapor-db-2"; then pass C 3 "DB subnet group silapor-db-subnet has db-1 & db-2"; else fail C 3 "DB subnet group missing subnets" "Add silapor-db-1 and silapor-db-2"; fi
else fail C 3 "DB subnet group silapor-db-subnet not found" "Create subnet group with silapor-db-1/2"; fi

DB_JSON=$(aws rds describe-db-instances --db-instance-identifier silapor-db --output json 2>/dev/null)
if [ -z "$DB_JSON" ]; then
    fail C 3 "RDS silapor-db not found" "Create RDS MySQL 'silapor-db' db.t3.micro Single-AZ public=no"
    fail C 1 "RDS storage 20gb gp2/autoscaling (skipped: RDS missing)" "Use 20 GB gp2, autoscaling disabled"
    fail C 3 "RDS credentials (skipped: RDS missing)" "Master user admin / DB silapor_db / password SiLapor2026!"
else
    status=$(echo "$DB_JSON" | jq -r '.DBInstances[0].DBInstanceStatus')
    klass=$(echo "$DB_JSON" | jq -r '.DBInstances[0].DBInstanceClass')
    engine=$(echo "$DB_JSON" | jq -r '.DBInstances[0].Engine')
    ver=$(echo "$DB_JSON" | jq -r '.DBInstances[0].EngineVersion')
    multi=$(echo "$DB_JSON" | jq -r '.DBInstances[0].MultiAZ')
    pub=$(echo "$DB_JSON" | jq -r '.DBInstances[0].PubliclyAccessible')
    user=$(echo "$DB_JSON" | jq -r '.DBInstances[0].MasterUsername')
    dbname=$(echo "$DB_JSON" | jq -r '.DBInstances[0].DBName')
    alloc=$(echo "$DB_JSON" | jq -r '.DBInstances[0].AllocatedStorage')
    stype=$(echo "$DB_JSON" | jq -r '.DBInstances[0].StorageType')
    maxalloc=$(echo "$DB_JSON" | jq -r '.DBInstances[0].MaxAllocatedStorage // 0')

    if [ "$status" = "available" ] && [ "$klass" = "db.t3.micro" ] && [[ "$engine" == mysql ]] && [[ "$ver" == 8.0* ]] && [ "$multi" = "false" ] && [ "$pub" = "false" ]; then
        pass C 3 "RDS silapor-db db.t3.micro MySQL 8.0 Single-AZ Public=no available"
    else
        fail C 3 "RDS config mismatch (status=$status class=$klass engine=$engine $ver multi=$multi public=$pub)" "Use db.t3.micro MySQL 8.0 Single-AZ Public Access No"
    fi
    if [ "$alloc" = "20" ] && [ "$stype" = "gp2" ] && { [ "$maxalloc" = "0" ] || [ "$maxalloc" = "20" ]; }; then
        pass C 1 "RDS storage 20 GB gp2, autoscaling disabled"
    else
        fail C 1 "RDS storage alloc=${alloc} type=${stype} maxalloc=${maxalloc}" "Use 20 GB gp2 with storage autoscaling disabled"
    fi
    if [ "$user" = "admin" ] && [ "$dbname" = "silapor_db" ]; then pass C 3 "RDS credentials admin / silapor_db"; else fail C 3 "RDS user=$user db=$dbname" "Master user admin, DB name silapor_db, password SiLapor2026!"; fi
fi

if aws s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; then
    pass C 3 "S3 bucket $BUCKET exists"
    pab=$(aws s3api get-public-access-block --bucket "$BUCKET" --output json 2>/dev/null)
    if [ -n "$pab" ] && echo "$pab" | jq -e '.PublicAccessBlockConfiguration.BlockPublicAcls and .PublicAccessBlockConfiguration.BlockPublicPolicy and .PublicAccessBlockConfiguration.IgnorePublicAcls and .PublicAccessBlockConfiguration.RestrictPublicBuckets' >/dev/null 2>&1; then
        pass C 1 "S3 Block Public Access fully ON"
    else
        fail C 1 "S3 Public Access Block not fully ON" "Enable all 4 Block Public Access settings"
    fi
    # prefixes (implicit via objects); check for any object under each prefix
    raw_ok=0; proc_ok=0
    aws s3api list-objects-v2 --bucket "$BUCKET" --prefix "raw/" --max-items 1 --query 'Contents[0].Key' --output text 2>/dev/null | grep -q '^raw/' && raw_ok=1
    aws s3api list-objects-v2 --bucket "$BUCKET" --prefix "processed/" --max-items 1 --query 'Contents[0].Key' --output text 2>/dev/null | grep -q '^processed/' && proc_ok=1
    if [ "$raw_ok" = "1" ] && [ "$proc_ok" = "1" ]; then pass C 1 "S3 prefixes raw/ and processed/ in use"; else fail C 1 "S3 prefixes raw/ or processed/ empty" "Upload/copy objects to raw/ and processed/"; fi
else
    fail C 3 "S3 bucket $BUCKET not found" "Create bucket silapor-media-<ACCOUNT_ID>, BPA ON, raw/+processed/"
    fail C 1 "S3 Public Access Block (skipped: bucket missing)" "Enable Block Public Access"
    fail C 1 "S3 prefixes (skipped: bucket missing)" "Use raw/ and processed/ prefixes"
fi

subtotal C

echo ""
# ============================================================
# MODUL D — Web Tier Elastis (20 pts)
# ============================================================
hdr D "Web Tier Elastis"

LT_NAME=silapor-web-lt
LT_EXISTS=$(aws ec2 describe-launch-templates --launch-template-names "$LT_NAME" --query 'LaunchTemplates[0].LaunchTemplateName' --output text 2>/dev/null)
if [ -n "${LT_EXISTS:-}" ] && [ "$LT_EXISTS" != "None" ]; then
    ltd=$(aws ec2 describe-launch-template-versions --launch-template-name "$LT_NAME" --versions '$Latest' --query 'LaunchTemplateVersions[0].LaunchTemplateData' --output json 2>/dev/null)
    itype=$(echo "$ltd" | jq -r '.InstanceType')
    iam=$(echo "$ltd" | jq -r '.IamInstanceProfile.Name // empty')
    sgs=$(echo "$ltd" | jq -r '.SecurityGroupIds[]?' 2>/dev/null | head -1)
    ud=$(echo "$ltd" | jq -r '.UserData // empty' | base64 -d 2>/dev/null | grep -q 'SiLapor' && echo yes || echo no)
    if [ "$itype" = "t3.micro" ] && echo "$iam" | grep -qi 'LabInstanceProfile\|LabRole' && [ -n "$sgs" ] && [ "$ud" = "yes" ]; then
        pass D 4 "LT silapor-web-lt AL2023 t3.micro LabInstanceProfile SG web + User Data"
    else
        fail D 4 "LT config mismatch (type=$itype iam=$iam sg=$sgs ud=$ud)" "LT: AL2023 t3.micro LabInstanceProfile SG silapor-sg-web + Lampiran 1 user data"
    fi
else fail D 4 "Launch Template silapor-web-lt not found" "Create LT silapor-web-lt (AL2023 t3.micro LabInstanceProfile SG web + user data)"; fi

TG_WEB=$(aws elbv2 describe-target-groups --names silapor-tg-web --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null)
if [ -n "${TG_WEB:-}" ] && [ "$TG_WEB" != "None" ]; then
    tgjson=$(aws elbv2 describe-target-groups --names silapor-tg-web --output json 2>/dev/null)
    tt=$(echo "$tgjson" | jq -r '.TargetGroups[0].TargetType')
    proto=$(echo "$tgjson" | jq -r '.TargetGroups[0].Protocol')
    port=$(echo "$tgjson" | jq -r '.TargetGroups[0].Port')
    hc=$(echo "$tgjson" | jq -r '.TargetGroups[0].HealthCheckPath')
    if [ "$tt" = "instance" ] && [ "$proto" = "HTTP" ] && [ "$port" = "80" ] && [ "$hc" = "/" ]; then pass D 2 "TG silapor-tg-web Instances HTTP:80 health /"; else fail D 2 "TG web config (type=$tt proto=$proto port=$port hc=$hc)" "TG Instances HTTP 80 health /"; fi
else fail D 2 "Target Group silapor-tg-web not found" "Create TG silapor-tg-web Instances HTTP 80 health /"; fi

ALB_DNS=$(aws elbv2 describe-load-balancers --names silapor-alb --query 'LoadBalancers[0].DNSName' --output text 2>/dev/null)
ALB_ARN=$(aws elbv2 describe-load-balancers --names silapor-alb --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null)
if [ -n "${ALB_DNS:-}" ] && [ "$ALB_DNS" != "None" ]; then
    albjson=$(aws elbv2 describe-load-balancers --names silapor-alb --output json 2>/dev/null)
    scheme=$(echo "$albjson" | jq -r '.LoadBalancers[0].Scheme')
    subs=$(echo "$albjson" | jq -r '.LoadBalancers[0].AvailabilityZones[].SubnetId' 2>/dev/null)
    lister=$(aws elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" --query 'Listeners[0]' --output json 2>/dev/null)
    lproto=$(echo "$lister" | jq -r '.Protocol')
    lport=$(echo "$lister" | jq -r '.Port')
    ltg=$(echo "$lister" | jq -r '.DefaultActions[0].TargetGroupArn // empty')
    if [ "$scheme" = "internet-facing" ] && echo "$subs" | grep -q "silapor-pub" && [ "$lproto" = "HTTP" ] && [ "$lport" = "80" ] && echo "$ltg" | grep -q "silapor-tg-web"; then
        pass D 4 "ALB silapor-alb internet-facing pub subnets, HTTP:80 -> tg-web"
    else
        fail D 4 "ALB config (scheme=$scheme)" "ALB internet-facing pub-1/2, HTTP 80 -> silapor-tg-web"
    fi
else fail D 4 "ALB silapor-alb not found" "Create ALB silapor-alb internet-facing pub subnets HTTP80 -> tg-web"; fi

ASG=silapor-web-asg
ASG_JSON=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" --output json 2>/dev/null)
if [ -n "$ASG_JSON" ]; then
    asg_subnets=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].VPCZoneIdentifier')
    asg_tg=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].TargetGroupARNs[]?' 2>/dev/null)
    hc_type=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].HealthCheckType')
    hc_grace=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].HealthCheckGracePeriod')
    lt_ok=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].LaunchTemplate.LaunchTemplateName // empty')
    if echo "$asg_subnets" | grep -q "silapor-app" && echo "$asg_tg" | grep -q "silapor-tg-web" && [ "$hc_type" = "ELB" ] && [ "$hc_grace" = "120" ] && echo "$lt_ok" | grep -q "silapor-web-lt"; then
        pass D 3 "ASG silapor-web-asg LT/app subnets/tg-web/ELB grace 120"
    else
        fail D 3 "ASG config mismatch (subnets=$asg_subnets tg=$asg_tg hc=$hc_type/$hc_grace lt=$lt_ok)" "ASG: LT silapor-web-lt, app subnets, tg-web, ELB health grace 120"
    fi
    min=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].MinSize')
    des=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].DesiredCapacity')
    max=$(echo "$ASG_JSON" | jq -r '.AutoScalingGroups[0].MaxSize')
    if [ "$min" = "2" ] && [ "$des" = "2" ] && [ "$max" = "4" ]; then pass D 2 "ASG capacity Min2/Desired2/Max4"; else fail D 2 "ASG capacity min=$min des=$des max=$max" "Set Min2 Desired2 Max4"; fi
    pol=$(aws autoscaling describe-policies --auto-scaling-group-name "$ASG" --query 'ScalingPolicies[?PolicyType==`TargetTrackingScaling`].TargetTrackingConfiguration' --output json 2>/dev/null)
    if echo "$pol" | jq -e '.[] | select(.PredefinedMetricSpecification.PredefinedMetricType=="ASGAverageCPUUtilization" and .TargetValue==50)' >/dev/null 2>&1; then pass D 2 "ASG target tracking CPU 50%"; else fail D 2 "ASG missing target tracking CPU 50%" "Add TargetTracking ASGAverageCPUUtilization 50"; fi
else
    fail D 3 "ASG silapor-web-asg not found" "Create ASG silapor-web-asg (LT, app subnets, tg-web, ELB grace 120)"
    fail D 2 "ASG capacity (skipped: ASG missing)" "Set Min2 Desired2 Max4"
    fail D 2 "ASG target tracking (skipped: ASG missing)" "Add CPU 50 target tracking"
fi

# ALB rule priority 10 /api* -> tg-api
if [ -n "${ALB_ARN:-}" ] && [ "$ALB_ARN" != "None" ]; then
    LR=$(aws elbv2 describe-rules --listener-arn $(aws elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" --query 'Listeners[0].ListenerArn' --output text) --output json 2>/dev/null)
    rule=$(echo "$LR" | jq -c '.Rules[] | select(.Priority==10)' 2>/dev/null | head -1)
    cond=$(echo "$rule" | jq -r '[.Conditions[] | select(.Field=="path-pattern") | .Values[]] | join(",")' 2>/dev/null)
    tgt=$(echo "$rule" | jq -r '.Actions[0].TargetGroupArn // empty' 2>/dev/null)
    if [[ "$cond" == *"/api*" ]] && echo "$tgt" | grep -q "silapor-tg-api"; then pass D 3 "ALB rule priority 10 /api* -> silapor-tg-api"; else fail D 3 "ALB rule priority 10 missing/mismatch (cond=$cond)" "Add rule priority 10 path /api* -> silapor-tg-api"; fi
else fail D 3 "ALB listener rule (skipped: ALB missing)" "Add rule priority 10 /api* -> silapor-tg-api"; fi

subtotal D

echo ""
# ============================================================
# MODUL E — API Berbasis Container (20 pts)
# ============================================================
hdr E "API Berbasis Container"

ECR=$(aws ecr describe-repositories --repository-names silapor-api-repo --query 'Repositories[0].RepositoryName' --output text 2>/dev/null)
if [ -n "${ECR:-}" ] && [ "$ECR" != "None" ]; then
    if aws ecr describe-images --repository-name silapor-api-repo --image-ids imageTag=v1 >/dev/null 2>&1; then pass E 3 "ECR silapor-api-repo with image v1"; else fail E 3 "ECR repo missing image v1" "Push image tagged v1 to silapor-api-repo"; fi
else fail E 3 "ECR repository silapor-api-repo not found" "Create ECR silapor-api-repo and push image v1"; fi

CLUSTER_ARN=$(aws ecs list-clusters --query "clusterArns[?contains(@, 'silapor-cluster')]" --output text 2>/dev/null | head -1)
if [ -n "${CLUSTER_ARN:-}" ] && [ "$CLUSTER_ARN" != "None" ]; then pass E 1 "ECS cluster silapor-cluster (Fargate)"; else fail E 1 "ECS cluster silapor-cluster not found" "Create ECS cluster silapor-cluster"; fi

TD_ARN=$(aws ecs list-task-definitions --family-prefix silapor-api-task --status ACTIVE --query 'taskDefinitionArns[0]' --output text 2>/dev/null)
if [ -n "${TD_ARN:-}" ] && [ "$TD_ARN" != "None" ]; then
    TD=$(aws ecs describe-task-definition --task-definition "$TD_ARN" --output json 2>/dev/null)
    cpu=$(echo "$TD" | jq -r '.taskDefinition.cpu'); mem=$(echo "$TD" | jq -r '.taskDefinition.memory')
    net=$(echo "$TD" | jq -r '.taskDefinition.networkMode'); role=$(echo "$TD" | jq -r '.taskDefinition.taskRoleArn')
    port=$(echo "$TD" | jq -r '.taskDefinition.containerDefinitions[0].portMappings[0].containerPort')
    tdk=1
    { [ "$cpu" = "512" ] || [ "$cpu" = "0.5" ]; } && tdk=0
    { [ "$mem" = "1024" ] || [ "$mem" = "1 GB" ]; } || tdk=0
    [ "$net" = "awsvpc" ] || tdk=0
    echo "$role" | grep -qi 'LabRole\|LabInstanceProfile' || tdk=0
    [ "$port" = "5000" ] || tdk=0
    if [ "$tdk" = "1" ]; then pass E 3 "Task def silapor-api-task Fargate 0.5vCPU/1GB awsvpc LabRole port5000"; else fail E 3 "Task def config (cpu=$cpu mem=$mem net=$net role=$role port=$port)" "Task def: Fargate 0.5vCPU/1GB awsvpc LabRole port 5000"; fi
    envs=$(echo "$TD" | jq -r '.taskDefinition.containerDefinitions[0].environment[]?.name' 2>/dev/null)
    envok=1
    for ev in DB_HOST DB_USER DB_PASS DB_NAME S3_BUCKET; do echo "$envs" | grep -qx "$ev" || envok=0; done
    if [ "$envok" = "1" ]; then pass E 3 "Task env DB_HOST/DB_USER/DB_PASS/DB_NAME/S3_BUCKET"; else fail E 3 "Task missing env vars" "Add env DB_HOST DB_USER DB_PASS DB_NAME S3_BUCKET"; fi
else
    fail E 3 "Task definition silapor-api-task not found" "Create task def Fargate 0.5vCPU/1GB awsvpc LabRole port 5000"
    fail E 3 "Task env vars (skipped: task def missing)" "Add DB_HOST DB_USER DB_PASS DB_NAME S3_BUCKET"
fi

TG_API=$(aws elbv2 describe-target-groups --names silapor-tg-api --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null)
if [ -n "${TG_API:-}" ] && [ "$TG_API" != "None" ]; then
    tgj=$(aws elbv2 describe-target-groups --names silapor-tg-api --output json 2>/dev/null)
    tt=$(echo "$tgj" | jq -r '.TargetGroups[0].TargetType'); proto=$(echo "$tgj" | jq -r '.TargetGroups[0].Protocol'); port=$(echo "$tgj" | jq -r '.TargetGroups[0].Port'); hc=$(echo "$tgj" | jq -r '.TargetGroups[0].HealthCheckPath')
    if [ "$tt" = "ip" ] && [ "$proto" = "HTTP" ] && [ "$port" = "5000" ] && [ "$hc" = "/api/health" ]; then pass E 2 "TG silapor-tg-api IP HTTP:5000 health /api/health"; else fail E 2 "TG api config (type=$tt port=$port hc=$hc)" "TG IP HTTP 5000 health /api/health"; fi
else fail E 2 "Target Group silapor-tg-api not found" "Create TG silapor-tg-api IP HTTP 5000 health /api/health"; fi

SVC_ARN=$(aws ecs list-services --cluster "$CLUSTER_ARN" --query "serviceArns[?contains(@, 'silapor-api-service')]" --output text 2>/dev/null | head -1)
if [ -n "${SVC_ARN:-}" ] && [ "$SVC_ARN" != "None" ]; then
    SVC=$(aws ecs describe-services --cluster "$CLUSTER_ARN" --services "$SVC_ARN" --output json 2>/dev/null)
    des=$(echo "$SVC" | jq -r '.services[0].desiredCount'); run=$(echo "$SVC" | jq -r '.services[0].runningCount')
    ltype=$(echo "$SVC" | jq -r '.services[0].launchType'); pubip=$(echo "$SVC" | jq -r '.services[0].networkConfiguration.awsvpcConfiguration.assignPublicIp')
    sg=$(echo "$SVC" | jq -r '.services[0].networkConfiguration.awsvpcConfiguration.securityGroups[0]')
    subnets=$(echo "$SVC" | jq -r '.services[0].networkConfiguration.awsvpcConfiguration.subnets[]?' 2>/dev/null)
    lb=$(echo "$SVC" | jq -r '.services[0].loadBalancers[0].targetGroupArn // empty')
    ok=1
    [ "$des" = "2" ] || ok=0
    [ "${run:-0}" -ge 1 ] || ok=0
    [ "$ltype" = "FARGATE" ] || ok=0
    [ "$pubip" = "DISABLED" ] || ok=0
    echo "$sg" | grep -q "silapor-sg-api" || ok=0
    echo "$subnets" | grep -q "silapor-app" || ok=0
    echo "$lb" | grep -q "silapor-tg-api" || ok=0
    if [ "$ok" = "1" ]; then pass E 4 "ECS service silapor-api-service desired2/running/FARGATE/no public IP/SG api/app subnets/tg-api"; else fail E 4 "ECS service config (des=$des run=$run lt=$ltype pubip=$pubip sg=$sg lb=$lb)" "Service: desired2, FARGATE, assignPublicIp DISABLED, SG api, app subnets, ALB->tg-api"; fi
else
    fail E 4 "ECS service silapor-api-service not found" "Create service desired2 FARGATE no public IP SG api app subnets ALB->tg-api"
fi

# Live API through ALB
if [ -n "${ALB_DNS:-}" ] && [ "$ALB_DNS" != "None" ]; then
    H=$(curl -s -m 10 "$ALB_DNS/api/health" 2>/dev/null)
    HC=$(curl -s -o /dev/null -m 10 -w "%{http_code}" "$ALB_DNS/api/health" 2>/dev/null)
    if [ "$HC" = "200" ] && echo "$H" | jq -e '.status=="healthy" and .db_connected==true' >/dev/null 2>&1; then
        pass E 2 "Live GET /api/health -> 200 healthy+db_connected via ALB"
        PCC=$(curl -s -o /dev/null -m 10 -w "%{http_code}" -X POST "$ALB_DNS/api/laporan" -H 'Content-Type: application/json' -d '{"pelapor":"Verify","isi":"verifikasi otomatis"}' 2>/dev/null)
        GL=$(curl -s -m 10 "$ALB_DNS/api/laporan" 2>/dev/null)
        if [ "$PCC" = "201" ] && echo "$GL" | jq -e '.items[] | select(.pelapor=="Verify")' >/dev/null 2>&1; then
            pass E 2 "Live POST /api/laporan -> 201 & GET returns row"
        else
            fail E 2 "Live POST/GET /api/laporan (post=$PCC)" "Ensure POST /api/laporan returns 201 and GET persists row"
        fi
    else
        fail E 2 "Live GET /api/health via ALB (code=$HC body=$H)" "Ensure API healthy & DB connected behind ALB"
        fail E 2 "Live /api/laporan (skipped: health failed)" "Ensure /api/laporan POST 201 + GET persists"
    fi
else
    fail E 2 "Live API via ALB (skipped: ALB missing)" "Deploy API behind ALB and test /api/health + /api/laporan"
    fail E 2 "Live /api/laporan (skipped: ALB missing)" "Test POST 201 + GET persists"
fi

subtotal E

echo ""
# ============================================================
# MODUL F — Serverless (10 pts)
# ============================================================
hdr F "Serverless Image Processing"

LAMB_JSON=$(aws lambda get-function --function-name silapor-image-processor --output json 2>/dev/null)
if [ -n "$LAMB_JSON" ]; then
    rt=$(echo "$LAMB_JSON" | jq -r '.Configuration.Runtime'); arch=$(echo "$LAMB_JSON" | jq -r '.Configuration.Architectures[0]')
    to=$(echo "$LAMB_JSON" | jq -r '.Configuration.Timeout'); mem=$(echo "$LAMB_JSON" | jq -r '.Configuration.MemorySize')
    role=$(echo "$LAMB_JSON" | jq -r '.Configuration.Role'); dp=$(echo "$LAMB_JSON" | jq -r '.Configuration.Environment.Variables.DEST_PREFIX // empty')
    ok=1
    [ "$rt" = "python3.12" ] || ok=0
    [ "$arch" = "x86_64" ] || ok=0
    [ "$to" = "30" ] || ok=0
    [ "$mem" = "256" ] || ok=0
    echo "$role" | grep -qi 'LabRole\|LabInstanceProfile' || ok=0
    if [ "$ok" = "1" ]; then pass F 3 "Lambda silapor-image-processor py3.12 x86_64 30s/256MB LabRole"; else fail F 3 "Lambda config (rt=$rt arch=$arch to=$to mem=$mem role=$role)" "Lambda: py3.12 x86_64 30s 256MB LabRole"; fi
    if [ "$dp" = "processed/" ]; then pass F 1 "Lambda DEST_PREFIX=processed/"; else fail F 1 "Lambda DEST_PREFIX='$dp'" "Set env DEST_PREFIX=processed/"; fi
    TM=$(aws lambda list-event-source-mappings --function-name silapor-image-processor --output json 2>/dev/null)
    tb=$(echo "$TM" | jq -r '.EventSourceMappings[0].EventSourceArn // empty' 2>/dev/null | sed 's/.*://')
    tf=$(echo "$TM" | jq -r '.EventSourceMappings[0].FilterCriteria.Filters[0].Pattern // empty' 2>/dev/null)
    if [ -n "${tb:-}" ] && [ "$tb" != "None" ] && [ "$tb" = "$BUCKET" ] && echo "$tf" | grep -q 'raw/'; then pass F 2 "S3 trigger on $BUCKET prefix raw/"; else fail F 2 "S3 trigger bucket/prefix mismatch (bucket=$tb filter=$tf)" "Add S3 trigger $BUCKET prefix raw/"; fi
    # F4: code logic present
    CODE=$(aws lambda get-function --function-name silapor-image-processor --query 'Code.Location' --output text 2>/dev/null)
    if [ -n "${CODE:-}" ] && [ "$CODE" != "None" ]; then
        curl -s "$CODE" -o /tmp/lambdacode.zip 2>/dev/null
        if command -v unzip >/dev/null && unzip -o -q /tmp/lambdacode.zip -d /tmp/lambdacode 2>/dev/null; then
            if grep -rq 'processed_' /tmp/lambdacode/lambda_function.py 2>/dev/null && grep -rq 'verified' /tmp/lambdacode/lambda_function.py 2>/dev/null && grep -q 'DEST_PREFIX' /tmp/lambdacode/lambda_function.py 2>/dev/null; then
                pass F 2 "Lambda code copies to processed/processed_<file> + .json status verified"
            else fail F 2 "Lambda code missing processed_/verified/DEST_PREFIX logic" "Use Lampiran 3 code (processed_ prefix + metadata status verified)"; fi
        else fail F 2 "Could not inspect Lambda code" "Ensure Lambda package includes lambda_function.py with processed_/verified logic"; fi
    else fail F 2 "Lambda code location unavailable" "Ensure Lambda code deployed"; fi
    # F5: E2E invoke with synthetic event
    TK="raw/verify-$(date +%s).txt"
    printf 'verify' > /tmp/verify.txt
    aws s3api put-object --bucket "$BUCKET" --key "$TK" --body /tmp/verify.txt >/dev/null 2>&1
    cat > /tmp/vevent.json <<JSON
{"Records":[{"eventSource":"aws:s3","eventName":"ObjectCreated:Put","s3":{"bucket":{"name":"$BUCKET"},"object":{"key":"$TK"}}}]}
JSON
    aws lambda invoke --function-name silapor-image-processor --payload file:///tmp/vevent.json /tmp/vout.json >/dev/null 2>&1
    FN=$(basename "$TK")
    DK="processed/processed_${FN}"
    if aws s3api head-object --bucket "$BUCKET" --key "$DK" >/dev/null 2>&1 && aws s3api head-object --bucket "$BUCKET" --key "${DK}.json" >/dev/null 2>&1; then
        MS=$(aws s3api get-object --bucket "$BUCKET" --key "${DK}.json" /tmp/vmeta.json >/dev/null 2>&1 && jq -r '.status // empty' /tmp/vmeta.json 2>/dev/null)
        if [ "$MS" = "verified" ]; then pass F 2 "E2E raw/ -> processed/processed_<file> + .json status=verified"; else fail F 2 "E2E metadata status='$MS'" "Ensure metadata .json status=verified"; fi
    else fail F 2 "E2E processed copy/metadata missing" "Ensure Lambda writes processed/processed_<file> and .json"; fi
    aws s3api delete-object --bucket "$BUCKET" --key "$TK" >/dev/null 2>&1 || true
    aws s3api delete-object --bucket "$BUCKET" --key "$DK" >/dev/null 2>&1 || true
    aws s3api delete-object --bucket "$BUCKET" --key "${DK}.json" >/dev/null 2>&1 || true
else
    fail F 3 "Lambda silapor-image-processor not found" "Create Lambda py3.12 x86_64 30s/256MB LabRole"
    fail F 1 "Lambda DEST_PREFIX (skipped: missing)" "Set DEST_PREFIX=processed/"
    fail F 2 "S3 trigger (skipped: missing)" "Add S3 trigger raw/"
    fail F 2 "Lambda code logic (skipped: missing)" "Use Lampiran 3 code"
    fail F 2 "E2E (skipped: missing)" "Test raw/ -> processed/ + metadata"
fi

subtotal F

echo ""
# ============================================================
# MODUL Tags — Tag Wajib (5 pts)
# ============================================================
hdr Tags "Tag Wajib (Project=SiLapor, Env=Prod on 6 resources)"
VPC_ARN=$(aws ec2 describe-vpcs --vpc-ids "${VPC_ID:-}" --query 'Vpcs[0].VpcId' --output text 2>/dev/null)
# build resource IDs for tag check
R_VPC="$VPC_ID"
R_ALB="$ALB_ARN"
R_ASG=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" --query 'AutoScalingGroups[0].AutoScalingGroupARN' --output text 2>/dev/null)
R_RDS="arn:aws:rds:${REGION}:${ACCOUNT_ID}:db:silapor-db"
R_ECS="$CLUSTER_ARN"
R_LAMBDA=$(aws lambda get-function --function-name silapor-image-processor --query 'Configuration.FunctionArn' --output text 2>/dev/null)
check_tags "$R_VPC" "$R_ALB" "$R_ASG" "$R_RDS" "$R_ECS" "$R_LAMBDA"
subtotal Tags

# ============================================================
# FINAL SUMMARY
# ============================================================
TOTAL=0; MAXT=100
echo ""
echo "=============================================="
echo " SiLapor! Verification Score — LKS-${N}"
echo "=============================================="
for m in A B C D E F Tags; do
    printf '  Modul %-4s : %2d/%d\n' "$m" "${E[$m]}" "${MAX_OF[$m]}"
    TOTAL=$(( TOTAL + ${E[$m]} ))
done
echo "----------------------------------------------"
echo "  TOTAL: ${TOTAL}/${MAXT}"
if [ "$TOTAL" -eq "$MAXT" ]; then echo "  RESULT: PERFECT SCORE"
elif [ "$TOTAL" -ge 80 ]; then echo "  RESULT: PASSED (>=80%)"
else echo "  RESULT: NEEDS IMPROVEMENT (<80%)"; fi
echo "=============================================="
exit 0