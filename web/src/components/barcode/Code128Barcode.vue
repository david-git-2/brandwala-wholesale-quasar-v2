<template>
  <svg
    ref="svgRef"
    class="tf-code128-svg"
    role="img"
    :aria-label="`Code 128 barcode ${value}`"
  />
</template>

<script setup lang="ts">
import { onMounted, ref, watch } from 'vue';
import { renderCode128ToSvgElement } from './barcodeSvgExport';

const props = withDefaults(
  defineProps<{
    value: string;
    height?: number;
    width?: number;
    displayValue?: boolean;
    margin?: number;
    fontSize?: number;
  }>(),
  {
    height: 40,
    width: 1.4,
    displayValue: false,
    margin: 4,
    fontSize: 11,
  },
);

const svgRef = ref<SVGElement | null>(null);

const render = () => {
  if (!svgRef.value) return;
  renderCode128ToSvgElement(svgRef.value, props.value, {
    height: props.height,
    width: props.width,
    displayValue: props.displayValue,
    margin: props.margin,
    fontSize: props.fontSize,
  });
};

onMounted(render);

watch(
  () => [props.value, props.height, props.width, props.displayValue, props.margin, props.fontSize],
  render,
);
</script>

<style scoped>
.tf-code128-svg {
  display: block;
  width: 100%;
  height: auto;
  max-height: 54px;
  background: #ffffff;
}
</style>
