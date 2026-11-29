locals {
  vpc_bia = data.aws_vpc.bia.id
}


locals {
  sub_net-1 = data.aws_subnet.sub_1.id
  sub_net-2 = data.aws_subnet.sub_2.id
}
