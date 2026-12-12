# 규칙 1: 인터넷 전체(0.0.0.0/0)에 열어도 되는 포트는 80/443 뿐. 특히 SSH(22)·RDP(3389)·DB 포트는 절대 금지
package main

import rego.v1

allowed_public_ports := {80, 443}

created_or_updated(rc) if {
	some action in rc.change.actions
	action in {"create", "update"}
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_vpc_security_group_ingress_rule"
	created_or_updated(rc)
	rc.change.after.cidr_ipv4 == "0.0.0.0/0"
	not rc.change.after.from_port in allowed_public_ports
	msg := sprintf("%s: 0.0.0.0/0 에 포트 %v 를 열 수 없습니다 (허용: 80, 443)", [rc.address, rc.change.after.from_port])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_vpc_security_group_ingress_rule"
	created_or_updated(rc)
	rc.change.after.cidr_ipv4 == "0.0.0.0/0"
	rc.change.after.ip_protocol == "-1"
	msg := sprintf("%s: 0.0.0.0/0 에서 모든 포트를 여는 규칙은 금지입니다", [rc.address])
}

# 규칙 2: DB·캐시는 인터넷에 공개 금지, 저장 암호화 필수
deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_db_instance"
	created_or_updated(rc)
	rc.change.after.publicly_accessible == true
	msg := sprintf("%s: RDS를 공개(publicly_accessible)로 만들 수 없습니다", [rc.address])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_db_instance"
	created_or_updated(rc)
	rc.change.after.storage_encrypted != true
	msg := sprintf("%s: RDS 저장 암호화(storage_encrypted)가 꺼져 있습니다", [rc.address])
}
