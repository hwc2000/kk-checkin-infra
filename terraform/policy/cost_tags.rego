# 규칙 3: 인스턴스 크기 상한 (과제 예산 보호)
# 규칙 4: 필수 태그 (누가·무엇을 위해 만든 자원인지 — 정리·비용 추적용)
package main

import rego.v1

allowed_ec2_types := {"t3.micro", "t3.small", "t3.medium"}

allowed_db_classes := {"db.t4g.micro", "db.t4g.small"}

required_tags := {"Project", "Owner", "ManagedBy"}

deny contains msg if {
	some rc in input.resource_changes
	rc.type in {"aws_launch_template", "aws_instance"}
	some action in rc.change.actions
	action in {"create", "update"}
	not rc.change.after.instance_type in allowed_ec2_types
	msg := sprintf("%s: 인스턴스 크기 %v 는 허용 목록 %v 밖입니다", [rc.address, rc.change.after.instance_type, allowed_ec2_types])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_db_instance"
	some action in rc.change.actions
	action in {"create", "update"}
	not rc.change.after.instance_class in allowed_db_classes
	msg := sprintf("%s: DB 크기 %v 는 허용 목록 %v 밖입니다", [rc.address, rc.change.after.instance_class, allowed_db_classes])
}

# tags_all(기본 태그 포함)이 있는 자원만 검사한다
deny contains msg if {
	some rc in input.resource_changes
	some action in rc.change.actions
	action == "create"
	tags := object.get(rc.change.after, "tags_all", null)
	tags != null
	some tag in required_tags
	not tag in object.keys(tags)
	msg := sprintf("%s: 필수 태그 %v 가 없습니다", [rc.address, tag])
}
