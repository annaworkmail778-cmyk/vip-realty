import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { AreaPage, areaMetadata } from "@/components/AreaPage";
import { isDistrictId } from "@/lib/listings/areas";

type Params = { params: Promise<{ district: string }> };

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  const { district } = await params;
  return isDistrictId(district) ? areaMetadata(district) : {};
}

export default async function DistrictPage({ params }: Params) {
  const { district } = await params;
  if (!isDistrictId(district)) notFound();
  return <AreaPage district={district} />;
}
