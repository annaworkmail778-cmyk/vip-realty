import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { AreaPage, areaMetadata } from "@/components/AreaPage";
import { isAreaType, isDistrictId } from "@/lib/listings/areas";

type Params = { params: Promise<{ district: string; type: string }> };

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  const { district, type } = await params;
  return isDistrictId(district) && isAreaType(type) ? areaMetadata(district, type) : {};
}

export default async function DistrictTypePage({ params }: Params) {
  const { district, type } = await params;
  if (!isDistrictId(district) || !isAreaType(type)) notFound();
  return <AreaPage district={district} type={type} />;
}
