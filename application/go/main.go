package main

import (
	"bytes"
	"context"
	"fmt"
	"log"
	"os"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/config"
	"github.com/aws/aws-sdk-go-v2/service/s3"
	"github.com/aws/aws-sdk-go-v2/service/sqs"
)

func main() {
	endpoint := envOr("AWS_ENDPOINT_URL", "http://localstack:4566")
	queueURL := must("QUEUE_URL")
	bucket := must("BUCKET")

	resolver := aws.EndpointResolverWithOptionsFunc(func(_, _ string, _ ...interface{}) (aws.Endpoint, error) {
		return aws.Endpoint{URL: endpoint, HostnameImmutable: true, SigningRegion: "us-east-1"}, nil
	})

	cfg, err := config.LoadDefaultConfig(context.Background(),
		config.WithRegion("us-east-1"),
		config.WithEndpointResolverWithOptions(resolver),
	)
	if err != nil {
		log.Fatalf("aws config: %v", err)
	}

	sqsc := sqs.NewFromConfig(cfg)
	s3c := s3.NewFromConfig(cfg, func(o *s3.Options) { o.UsePathStyle = true })

	log.Printf("[go] consuming %s -> s3://%s", queueURL, bucket)

	for {
		out, err := sqsc.ReceiveMessage(context.Background(), &sqs.ReceiveMessageInput{
			QueueUrl:            &queueURL,
			MaxNumberOfMessages: 10,
			WaitTimeSeconds:     20,
		})
		if err != nil {
			log.Printf("[go] sqs receive: %v", err)
			time.Sleep(2 * time.Second)
			continue
		}
		for _, m := range out.Messages {
			transformed := fmt.Sprintf(`{"ts":"%s","payload":%q}`, time.Now().UTC().Format(time.RFC3339), strings.ToUpper(*m.Body))
			key := fmt.Sprintf("processed/%d-%s.json", time.Now().UnixNano(), *m.MessageId)

			if _, err := s3c.PutObject(context.Background(), &s3.PutObjectInput{
				Bucket: &bucket,
				Key:    &key,
				Body:   bytes.NewReader([]byte(transformed)),
			}); err != nil {
				log.Printf("[go] s3 put %s: %v", key, err)
				continue
			}
			log.Printf("[go] %s -> s3://%s/%s", *m.MessageId, bucket, key)

			if _, err := sqsc.DeleteMessage(context.Background(), &sqs.DeleteMessageInput{
				QueueUrl:      &queueURL,
				ReceiptHandle: m.ReceiptHandle,
			}); err != nil {
				log.Printf("[go] sqs delete %s: %v", *m.MessageId, err)
			}
		}
	}
}

func envOr(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func must(k string) string {
	v := os.Getenv(k)
	if v == "" {
		log.Fatalf("%s is required", k)
	}
	return v
}
